import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/api/worker_api.dart';

void main() {
  test('downloads synced evidence as authenticated binary content', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final jpeg = [255, 216, 255, 217];
    server.listen((request) async {
      expect(request.uri.path, '/api/v1/files/file-1/content');
      expect(request.headers.value('authorization'), 'Bearer test-token');
      request.response.headers.contentType = ContentType('image', 'jpeg');
      request.response.add(jpeg);
      await request.response.close();
    });
    final api = WorkerApi(Uri.parse('http://127.0.0.1:${server.port}/api/v1'));
    addTearDown(api.close);
    expect(await api.receiptPhotoContent('file-1', 'test-token'), jpeg);
  });

  test(
    'photo retry sends the same attachment and JPEG and checks the acknowledgment',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <(String, Map<String, String>, List<int>)>[];
      var wrongTarget = false;
      server.listen((request) async {
        final boundary = request.headers.contentType!.parameters['boundary']!;
        final bytes = await request.fold(
          <int>[],
          (all, next) => all..addAll(next),
        );
        final parts = latin1.decode(bytes).split('--$boundary\r\n').skip(1);
        final fields = <String, String>{};
        var image = <int>[];
        for (final part in parts) {
          final separator = part.indexOf('\r\n\r\n');
          final header = part.substring(0, separator);
          final name = RegExp(r'name="([^"]+)"').firstMatch(header)!.group(1)!;
          final value = part.substring(separator + 4).split('\r\n').first;
          if (name == 'file') {
            image = latin1.encode(value);
          } else {
            fields[name] = value;
          }
        }
        requests.add((request.uri.toString(), fields, image));
        request.response.statusCode = HttpStatus.created;
        request.response.write(
          jsonEncode({
            'id': 'file-1',
            'warehouseId': 'yiwu',
            'uploadId': fields['uploadId'],
            'purpose': fields['purpose'],
            'entityType': fields['entityType'],
            'entityId': wrongTarget ? 'other-line' : fields['entityId'],
            'sizeBytes': image.length,
          }),
        );
        await request.response.close();
      });
      final api = WorkerApi(
        Uri.parse('http://127.0.0.1:${server.port}/api/v1'),
      );
      addTearDown(api.close);
      final jpeg = Uint8List.fromList([255, 216, 255, 217]);
      final evidence = EvidenceUpload(
        id: 'stable-upload',
        kind: ReceiptPhotoKind.damage,
        entityId: 'receipt-line',
        takenAt: DateTime.utc(2026, 11, 29),
        jpeg: jpeg,
      );
      expect(
        await api.uploadReceiptPhoto('yiwu', evidence, 'test-token'),
        'file-1',
      );
      expect(
        await api.uploadReceiptPhoto('yiwu', evidence, 'test-token'),
        'file-1',
      );
      expect(requests.first.$1, '/api/v1/files?warehouseId=yiwu');
      expect(requests.first.$2, {
        'uploadId': 'stable-upload',
        'purpose': 'damage_photo',
        'entityType': 'receipt_line',
        'entityId': 'receipt-line',
        'takenAt': '2026-11-29T00:00:00.000Z',
      });
      expect(requests.first.$3, jpeg);
      expect(requests.last.$2, requests.first.$2);
      expect(requests.last.$3, requests.first.$3);
      wrongTarget = true;
      await expectLater(
        api.uploadReceiptPhoto('yiwu', evidence, 'test-token'),
        throwsA(
          isA<ApiFailure>().having((error) => error.status, 'status', 409),
        ),
      );
    },
  );
}
