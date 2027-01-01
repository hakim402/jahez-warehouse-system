import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'delivery_note_status.dart';
import 'dispatch.dart';
import 'receipt_evidence.dart';
import 'receipt_sync.dart';
import 'stock_age.dart';
import 'stock_movement.dart';
import 'worker_order.dart';
import 'worker_review.dart';

class ApiFailure implements Exception {
  const ApiFailure([this.status, this.code]);

  final int? status;
  final String? code;

  bool get unavailable => status == null || status! >= 500;
}

class Credentials {
  const Credentials._({
    required this.accessToken,
    required this.refreshToken,
    required this.sessionId,
    required this.userId,
    required this.tenantId,
    required this.role,
    this.name,
    this.sessionExpiresAt,
  });

  factory Credentials.fromJson(Map<String, Object?> json) {
    final user = json['user'] as Map<String, Object?>;
    final credentials = Credentials._(
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String,
      sessionId: json['sessionId'] as String,
      userId: user['id'] as String,
      tenantId: user['tenantId'] as String,
      role: user['role'] as String,
      name: user['name'] as String?,
      sessionExpiresAt: json['sessionExpiresAt'] == null
          ? null
          : DateTime.parse(json['sessionExpiresAt'] as String).toUtc(),
    );
    final fields = [
      credentials.accessToken,
      credentials.refreshToken,
      credentials.sessionId,
      credentials.userId,
      credentials.tenantId,
      credentials.role,
    ];
    if (fields.any((field) => field.isEmpty)) {
      throw const FormatException('Incomplete session');
    }
    return credentials;
  }

  final String accessToken;
  final String refreshToken;
  final String sessionId;
  final String userId;
  final String tenantId;
  final String role;
  final String? name;
  final DateTime? sessionExpiresAt;

  Map<String, Object?> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'sessionId': sessionId,
    if (sessionExpiresAt != null)
      'sessionExpiresAt': sessionExpiresAt!.toIso8601String(),
    'user': {
      'id': userId,
      'tenantId': tenantId,
      'role': role,
      if (name != null) 'name': name,
    },
  };
}

class Warehouse {
  Warehouse.fromJson(Map<String, Object?> json)
    : id = json['id'] as String,
      tenantId = json['tenantId'] as String,
      name = json['name'] as String {
    if ([id, tenantId, name.trim()].any((value) => value.isEmpty)) {
      throw const FormatException('Incomplete warehouse');
    }
  }

  final String id;
  final String tenantId;
  final String name;

  Map<String, String> toJson() => {
    'id': id,
    'tenantId': tenantId,
    'name': name,
  };
}

class WorkerApi {
  WorkerApi(this._baseUrl, {this._client});

  static const _timeout = Duration(seconds: 12);
  static const _uploadTimeout = Duration(seconds: 60);

  final Uri? _baseUrl;
  HttpClient? _client;

  Future<Credentials> signIn({
    required String phone,
    required String password,
    required String deviceId,
    required String tenantId,
  }) => _login('/auth/login', {'phone': phone}, password, deviceId, tenantId);

  Future<Credentials> signInWithEmail({
    required String email,
    required String password,
    required String deviceId,
    required String tenantId,
  }) => _login(
    '/auth/login/worker-email',
    {'email': email},
    password,
    deviceId,
    tenantId,
  );

  Future<Credentials> _login(
    String path,
    Map<String, String> identity,
    String password,
    String deviceId,
    String tenantId,
  ) async => Credentials.fromJson(
    await _request<Map<String, Object?>>(
      'POST',
      path,
      body: {
        ...identity,
        'password': password,
        'deviceId': deviceId,
        if (tenantId.isNotEmpty) 'tenantId': tenantId,
      },
    ),
  );

  Future<Credentials> refresh(String refreshToken) async =>
      Credentials.fromJson(
        await _request<Map<String, Object?>>(
          'POST',
          '/auth/refresh',
          body: {'refreshToken': refreshToken},
        ),
      );

  Future<Warehouse> getWarehouse(String id, String accessToken) async =>
      Warehouse.fromJson(
        await _request<Map<String, Object?>>(
          'GET',
          '/warehouses/$id',
          accessToken: accessToken,
        ),
      );

  Future<DeliveryNoteStatus> getDeliveryNoteStatus(
    String warehouseId,
    String fileId,
    String accessToken, {
    bool extract = false,
  }) async => DeliveryNoteStatus.fromJson(
    await _request<Map<String, Object?>>(
      extract ? 'POST' : 'GET',
      '/delivery-notes/${Uri.encodeComponent(fileId)}${extract ? '/extract' : ''}',
      accessToken: accessToken,
    ),
    fileId: fileId,
    warehouseId: warehouseId,
  );

  Future<List<WorkerOrder>> getReceivingQueue(
    String warehouseId,
    String accessToken,
  ) async {
    final rows = await _request<List<Object?>>(
      'GET',
      '/orders/awaiting',
      accessToken: accessToken,
      query: {'warehouseId': warehouseId},
    );
    return rows
        .map((row) => WorkerOrder.fromJson(row as Map<String, Object?>))
        .toList();
  }

  Future<void> signOut(String accessToken) async {
    await _request('POST', '/auth/logout', accessToken: accessToken);
  }

  Future<List<WorkerStock>> getStock(
    String warehouseId,
    String accessToken,
  ) async {
    final response = await _request<Map<String, Object?>>(
      'GET',
      '/stock',
      accessToken: accessToken,
      query: {'warehouseId': warehouseId},
    );
    if (response['warehouseId'] != warehouseId) {
      throw const FormatException('Unexpected stock warehouse');
    }
    return (response['balances'] as List)
        .cast<Map<String, Object?>>()
        .map(WorkerStock.fromJson)
        .toList();
  }

  Future<List<StockAgeLot>> getStockAge(
    String warehouseId,
    String accessToken,
  ) async {
    final response = await _request<Map<String, Object?>>(
      'GET',
      '/stock/age',
      accessToken: accessToken,
      query: {'warehouseId': warehouseId},
    );
    if (response['warehouseId'] != warehouseId) {
      throw const FormatException('Unexpected stock age warehouse');
    }
    return (response['age'] as List)
        .cast<Map<String, Object?>>()
        .map(StockAgeLot.fromJson)
        .toList();
  }

  Future<StockMovementPage> getStockMovements(
    String warehouseId,
    String accessToken, {
    required int limit,
    String? cursor,
  }) async {
    final response = await _request<Map<String, Object?>>(
      'GET',
      '/stock/movements',
      accessToken: accessToken,
      query: {'warehouseId': warehouseId, 'limit': '$limit', 'cursor': ?cursor},
    );
    if (response['warehouseId'] != warehouseId) {
      throw const FormatException('Unexpected stock movement warehouse');
    }
    return StockMovementPage(
      movements: (response['movements'] as List)
          .cast<Map<String, Object?>>()
          .map(StockMovement.fromJson)
          .toList(),
      nextCursor: response['nextCursor'] as String?,
    );
  }

  Future<DispatchPacking> confirmDispatch(
    Map<String, Object?> payload,
    String accessToken,
  ) async => DispatchPacking.fromJson(
    await _request<Map<String, Object?>>(
      'POST',
      '/dispatches',
      accessToken: accessToken,
      body: payload,
      decodeFailure: (status, body) {
        if (status != 409) return null;
        try {
          final json = jsonDecode(body) as Map<String, Object?>;
          final shortages = json['shortages'];
          return shortages == null
              ? null
              : DispatchShortage.fromJson(shortages);
        } on FormatException {
          return null;
        } on TypeError {
          return null;
        }
      },
    ),
  );

  Future<List<Map<String, Object?>>> getReceivingCatalog(
    String warehouseId,
    String token,
    String query,
  ) async => (await _request<List<Object?>>(
    'GET',
    '/receipts/catalog',
    accessToken: token,
    query: {'warehouseId': warehouseId, 'q': query},
  )).cast<Map<String, Object?>>();

  Future<List<Map<String, Object?>>> getReceivingCustomers(
    String warehouseId,
    String token,
    String query,
  ) async => (await _request<List<Object?>>(
    'GET',
    '/receipts/customers',
    accessToken: token,
    query: {'warehouseId': warehouseId, 'q': query},
  )).cast<Map<String, Object?>>();

  Future<ReceiptPushResult> pushReceipt(
    Map<String, Object?> payload,
    String accessToken,
  ) async => ReceiptPushResult.fromJson(
    await _request<Map<String, Object?>>(
      'POST',
      '/sync/push',
      accessToken: accessToken,
      body: {
        'operations': [payload],
      },
    ),
    payload,
  );

  Future<ReceivingChangePage> pullReceiving(
    String warehouseId,
    int cursor,
    String accessToken,
  ) async => ReceivingChangePage.fromJson(
    await _request<Map<String, Object?>>(
      'GET',
      '/sync/pull',
      accessToken: accessToken,
      query: {'warehouseId': warehouseId, 'cursor': '$cursor'},
    ),
    cursor,
  );

  Future<bool> pushAvailable(String provider, String token) async =>
      (await _request<ReviewJson>(
        'GET',
        '/staff/push',
        accessToken: token,
      ))[provider] ==
      true;

  Future<void> updatePush(
    String provider,
    String installation,
    String? target,
    String token, {
    bool sound = true,
  }) async {
    if (target == null) {
      await _request<void>(
        'DELETE',
        '/staff/push/$provider',
        accessToken: token,
      );
      return;
    }
    final ack = await _request<ReviewJson>(
      'PUT',
      '/staff/push',
      accessToken: token,
      body: {
        'provider': provider,
        'installationId': installation,
        'target': {'token': target, 'sound': sound},
      },
    );
    if (ack['installationId'] != installation || ack['provider'] != provider) {
      throw const FormatException('Unexpected subscription acknowledgment');
    }
  }

  Future<WorkerInboxItem> inboxItem(String id, String token) async =>
      WorkerInboxItem(
        await _request<ReviewJson>(
          'GET',
          '/staff/inbox/${Uri.encodeComponent(id)}',
          accessToken: token,
          query: {'includeMessages': '1'},
        ),
      );

  Future<WorkerInboxPage> getOfficeInbox(String token, {String? after}) async =>
      WorkerInboxPage(
        await _request<ReviewJson>(
          'GET',
          '/staff/inbox',
          accessToken: token,
          query: {'after': ?after, 'includeMessages': '1'},
        ),
      );

  Future<WorkerInboxItem> openOfficeRequest(String id, String token) async =>
      WorkerInboxItem(
        await _request<ReviewJson>(
          'PATCH',
          '/staff/inbox/${Uri.encodeComponent(id)}/open',
          accessToken: token,
          query: {'includeMessages': '1'},
        ),
      );

  String _reviewPath(String warehouse, String id) =>
      '/warehouses/${Uri.encodeComponent(warehouse)}/receipt-reviews/${Uri.encodeComponent(id)}';

  Future<WorkerReview> getOfficeReview(
    String warehouse,
    String id,
    String token,
  ) async => WorkerReview(
    await _request<ReviewJson>(
      'GET',
      _reviewPath(warehouse, id),
      accessToken: token,
    ),
  );

  Future<void> writeOfficeReview(
    String warehouse,
    String id,
    String token, {
    required bool reply,
    required ReviewJson command,
  }) async {
    final action = reply ? 'reply' : 'view';
    final result = await _request<ReviewJson>(
      'POST',
      '${_reviewPath(warehouse, id)}/$action',
      accessToken: token,
      body: command,
      decodeFailure: (status, body) {
        if (status != 409) return null;
        try {
          final code = (jsonDecode(body) as Map)['code'];
          return ApiFailure(status, code is String ? code : null);
        } on FormatException {
          return const ApiFailure(409);
        } on TypeError {
          return const ApiFailure(409);
        }
      },
    );
    if (result['id'] != id ||
        result['revision'] is! int ||
        result['status'] is! String) {
      throw const FormatException('Invalid review acknowledgment');
    }
  }

  Future<ReceiptAcknowledgment> getReceipt(
    String receiptId,
    String accessToken,
  ) async => ReceiptAcknowledgment.fromJson(
    await _request<Map<String, Object?>>(
      'GET',
      '/receipts/$receiptId',
      accessToken: accessToken,
    ),
  );

  Future<Uint8List> catalogPhotoContent(
    String warehouseId,
    String digest,
    String token, {
    bool catalog = false,
  }) => _request<Uint8List>(
    'GET',
    '/stock/product-photos/${Uri.encodeComponent(digest)}',
    query: {'warehouseId': warehouseId, if (catalog) 'catalog': 'true'},
    accessToken: token,
    binary: true,
  );

  Future<Uint8List> receiptPhotoContent(String fileId, String token) =>
      _request<Uint8List>(
        'GET',
        '/files/${Uri.encodeComponent(fileId)}/content',
        accessToken: token,
        binary: true,
      );

  Future<Map<String, Object?>> getReceiptEvidence(
    String receiptId,
    String token, {
    String? after,
  }) => _request<Map<String, Object?>>(
    'GET',
    '/receipts/${Uri.encodeComponent(receiptId)}/evidence',
    query: {'after': ?after},
    accessToken: token,
  );

  Future<List<ReceiptEvidenceRequest>> getReceiptEvidenceRequests(
    ReceiptAcknowledgment receipt,
    String accessToken,
  ) async {
    final collection = '/warehouses/${receipt.warehouseId}/receipt-reviews';
    var reviewId = receipt.reviewId;
    if (reviewId == null) {
      // Older archives did not retain reviewId. The worker list only includes their own reviews.
      String? cursor;
      final seen = <String>{};
      do {
        final page = await _request<Map<String, Object?>>(
          'GET',
          collection,
          accessToken: accessToken,
          query: cursor == null ? null : {'after': cursor},
        );
        for (final row
            in (page['reviews'] as List).cast<Map<String, Object?>>()) {
          if (row['receiptId'] == receipt.id &&
              row['warehouseId'] == receipt.warehouseId) {
            reviewId = row['id'] as String;
            break;
          }
        }
        cursor = page['nextCursor'] as String?;
      } while (reviewId == null && cursor != null && seen.add(cursor));
    }
    if (reviewId == null) return [];
    final review = await _request<Map<String, Object?>>(
      'GET',
      '$collection/$reviewId',
      accessToken: accessToken,
    );
    return readEvidenceRequests(
      review,
      reviewId: reviewId,
      warehouseId: receipt.warehouseId,
      receiptId: receipt.id,
    );
  }

  Future<String> uploadReceiptPhoto(
    String warehouseId,
    EvidenceUpload photo,
    String accessToken,
  ) => _uploadPhoto(
    warehouseId,
    accessToken,
    uploadId: photo.id,
    purpose: photo.kind.purpose,
    jpeg: photo.jpeg,
    takenAt: photo.takenAt,
    filename: 'evidence.jpg',
    allowLimitedAck: photo.kind.isPaperwork,
    entityType: photo.entityType,
    entityId: photo.entityId,
  );

  Future<String> uploadDeliveryNote(
    String warehouseId,
    String accessToken, {
    required String uploadId,
    required List<int> jpeg,
    required DateTime takenAt,
  }) => _uploadPhoto(
    warehouseId,
    accessToken,
    uploadId: uploadId,
    purpose: 'delivery_note',
    jpeg: jpeg,
    takenAt: takenAt,
    filename: 'delivery-note.jpg',
  );

  Future<String> _uploadPhoto(
    String warehouseId,
    String accessToken, {
    required String uploadId,
    required String purpose,
    required List<int> jpeg,
    required DateTime takenAt,
    required String filename,
    String? entityType,
    String? entityId,
    bool allowLimitedAck = false,
  }) async {
    final base = _baseUrl;
    if (base == null) throw StateError('Missing API configuration');
    final request = http.MultipartRequest('POST', base)
      ..fields.addAll({
        'uploadId': uploadId,
        'purpose': purpose,
        'entityType': ?entityType,
        'entityId': ?entityId,
        'takenAt': takenAt.toUtc().toIso8601String(),
      })
      ..files.add(
        http.MultipartFile.fromBytes(
          'file',
          jpeg,
          filename: filename,
          contentType: MediaType('image', 'jpeg'),
        ),
      );
    final response = await _request<Map<String, Object?>>(
      'POST',
      '/files',
      accessToken: accessToken,
      query: {'warehouseId': warehouseId},
      multipart: request,
    );
    final id = response['id'];
    if (id is! String ||
        id.isEmpty ||
        response['warehouseId'] != warehouseId ||
        response['uploadId'] != uploadId ||
        response['purpose'] != purpose ||
        response['entityType'] != entityType ||
        response['entityId'] != entityId ||
        (allowLimitedAck
            ? response['contentType'] != 'image/jpeg' ||
                  (response.containsKey('sizeBytes') &&
                      response['sizeBytes'] != jpeg.length)
            : response['sizeBytes'] != jpeg.length)) {
      throw const ApiFailure(409);
    }
    return id;
  }

  Future<T> _request<T>(
    String method,
    String path, {
    String? accessToken,
    Map<String, Object?>? body,
    Map<String, String>? query,
    http.MultipartRequest? multipart,
    bool binary = false,
    Exception? Function(int status, String body)? decodeFailure,
  }) async {
    final base = _baseUrl;
    if (base == null) throw StateError('Missing API configuration');
    final client = _client ??= HttpClient();

    HttpClientRequest? request;
    var timedOut = false;
    try {
      return await (() async {
        final outgoing = await client.openUrl(
          method,
          base.replace(path: '${base.path}$path', queryParameters: query),
        );
        request = outgoing;
        if (timedOut) {
          outgoing.abort();
          throw const ApiFailure();
        }
        outgoing.followRedirects = false;
        outgoing.headers.set(
          HttpHeaders.acceptHeader,
          binary ? 'image/*' : 'application/json',
        );
        if (accessToken != null) {
          outgoing.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $accessToken',
          );
        }
        if (multipart != null) {
          final stream = multipart.finalize();
          multipart.headers.forEach(outgoing.headers.set);
          outgoing.contentLength = multipart.contentLength;
          await outgoing.addStream(stream);
        } else if (body != null) {
          outgoing.headers.contentType = ContentType.json;
          outgoing.write(jsonEncode(body));
        }

        final response = await outgoing.close();
        final status = response.statusCode;
        if (binary && status >= 200 && status < 300) {
          final bytes = BytesBuilder(copy: false);
          await for (final chunk in response) {
            bytes.add(chunk);
          }
          return bytes.takeBytes() as T;
        }
        final text = await utf8.decoder.bind(response).join();
        if (status < 200 || status >= 300) {
          final failure = decodeFailure?.call(status, text);
          if (failure != null) throw failure;
          // Only the documented ambiguous-company response changes sign-in UI.
          final companyRequired =
              status == 400 &&
              text.contains('tenantId is required for this phone');
          throw ApiFailure(status, companyRequired ? 'companyRequired' : null);
        }
        if (status == 204) return null as T;
        return jsonDecode(text) as T;
      })().timeout(multipart == null ? _timeout : _uploadTimeout);
    } on TimeoutException {
      timedOut = true;
      request?.abort();
      throw const ApiFailure();
    } on IOException {
      throw const ApiFailure();
    }
  }

  void close() => _client?.close(force: true);
}
