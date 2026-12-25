import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import 'office_requests.dart';

class OfficeSyncStatus extends StatelessWidget {
  const OfficeSyncStatus({super.key, required this.requests, this.reviewId});
  final OfficeRequests requests;
  final String? reviewId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: requests,
    builder: (context, _) {
      final s = WorkerStrings.of(context);
      final dates = MaterialLocalizations.of(context);
      final synced = reviewId == null
          ? requests.lastSynced
          : requests.detailSync[reviewId];
      final cached =
          reviewId != null && requests.cachedDetails.contains(reviewId);
      final time = synced?.toLocal();
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (requests.offline) ...[
                  const Icon(
                    Icons.cloud_off_outlined,
                    size: 16,
                    color: JahezColors.muted,
                  ),
                  Text(s.officeOffline),
                ],
                if (time != null)
                  Text(
                    s.officeLastSynced(
                      '${dates.formatShortDate(time)} · ${dates.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
                    ),
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: JahezColors.muted),
                  ),
              ],
            ),
            if (cached)
              Text(
                s.officeCachedDetail,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (reviewId == null && requests.partial)
              Text(
                s.officePartial,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      );
    },
  );
}
