enum DeliveryNoteStage {
  uploaded('uploaded'),
  queued('queued'),
  processing('processing'),
  waitingForReview('waiting_for_review'),
  failed('failed'),
  retakeRequested('retake_requested'),
  orderReady('order_ready'),
  received('received'),
  cancelled('cancelled');

  const DeliveryNoteStage(this.apiValue);

  final String apiValue;
}

class DeliveryNoteStatus {
  const DeliveryNoteStatus._(this.stage, this.order);

  factory DeliveryNoteStatus.fromJson(
    Map<String, Object?> json, {
    required String fileId,
    required String warehouseId,
  }) {
    if (json['fileId'] != fileId || json['warehouseId'] != warehouseId) {
      throw const FormatException('Unexpected delivery note scope');
    }
    final stage = DeliveryNoteStage.values
        .where((stage) => stage.apiValue == json['status'])
        .firstOrNull;
    final order = json['order'];
    if (order case {'id': final String id, 'orderNo': final String number}
        when stage == DeliveryNoteStage.orderReady &&
            id.isNotEmpty &&
            number.isNotEmpty) {
      return DeliveryNoteStatus._(DeliveryNoteStage.orderReady, (
        id: id,
        number: number,
      ));
    }
    if (stage == null ||
        stage == DeliveryNoteStage.orderReady ||
        order != null) {
      throw const FormatException('Invalid delivery note status');
    }
    return DeliveryNoteStatus._(stage, null);
  }

  final DeliveryNoteStage stage;
  final ({String id, String number})? order;
}
