import 'package:flutter/material.dart';

import '../../../../app/worker_theme.dart';

class ReceiptItemStrip extends StatelessWidget {
  const ReceiptItemStrip({
    super.key,
    required this.itemName,
    required this.cartonCount,
    this.itemPhoto,
  });
  final String itemName;
  final String cartonCount;
  final Widget? itemPhoto;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 60),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xfff8f5ff),
      border: Border.all(color: JahezColors.border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        ?itemPhoto,
        Expanded(
          flex: 2,
          child: Text(itemName, style: Theme.of(context).textTheme.titleMedium),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Text(cartonCount, textAlign: TextAlign.end),
          ),
        ),
      ],
    ),
  );
}
