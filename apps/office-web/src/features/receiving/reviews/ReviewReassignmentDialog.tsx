import { useRef, useState } from 'react';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { TriangleAlert } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import { useSession } from '../../../app/session';
import { FilterSelect } from '../../../shared/ui/FilterSelect';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { useManagedUsers } from '../../settings/settings-api';
import { getReceiptReview, reassignReceiptReview, type DashboardReview } from './review-api';
import styles from './Reviews.module.css';

const activeUsers = { search: '', role: '', active: 'true' };

export function ReviewReassignmentDialog({ review, onClose, returnFocus }: { review: DashboardReview; onClose: () => void; returnFocus?: () => HTMLElement | null }) {
  const { t } = useTranslation();
  const { session } = useSession();
  const queryClient = useQueryClient();
  const users = useManagedUsers(activeUsers);
  const [selected, setSelected] = useState('');
  const [revision, setRevision] = useState(review.revision);
  const [finished, setFinished] = useState(false);
  const [assigneeUnavailable, setAssigneeUnavailable] = useState(Boolean(review.assignee && !review.assignee.available));
  const commandId = useRef<string | null>(null);
  const options = (users.data?.pages.flatMap(page => page.users) ?? [])
    .filter(user => user.active && user.role !== 'worker' && user.warehouseIds.includes(review.warehouseId))
    .map(user => ({ value: user.id, label: user.name + ' · ' + t(user.role) }));
  const validSelection = selected === 'unassigned' || options.some(option => option.value === selected);

  const reload = useMutation({
    mutationFn: () => getReceiptReview(review.warehouseId, review.id),
    onSuccess: current => {
      setRevision(current.revision);
      setFinished(current.status === 'approved');
      if (current.assigneeId !== review.assignee?.id) setAssigneeUnavailable(false);
      commandId.current = null;
      save.reset();
      void users.refetch();
    },
  });
  const save = useMutation({
    mutationFn: () => reassignReceiptReview(review.warehouseId, review.id, {
      assigneeId: selected === 'unassigned' ? null : selected,
      expectedRevision: revision,
      clientOperationId: commandId.current ??= crypto.randomUUID(),
    }),
    onSuccess: () => {
      for (const resource of ['receipt-reviews', 'receipt-review-dashboard', 'receipt-review-rows']) {
        void queryClient.invalidateQueries({ queryKey: [resource, session?.user.tenantId, session?.user.id] });
      }
      onClose();
    },
    onError: error => {
      if (error instanceof ApiError && error.status === 400) {
        commandId.current = null;
        void users.refetch();
      }
    },
  });
  const conflict = save.error instanceof ApiError && save.error.status === 409;
  const busy = save.isPending || reload.isPending;
  const apply = (event: React.FormEvent) => {
    event.preventDefault();
    if (validSelection && !busy && !conflict && !finished) save.mutate();
  };

  return <OfficeDialog title={t('reviewReassignTitle')} onClose={onClose} returnFocus={returnFocus} busy={busy}>
    <div className="office-dialog-body">
      <p><strong><bdi>{review.receiptNo}</bdi></strong> · <bdi>{review.warehouseName}</bdi></p>
      {assigneeUnavailable && <p className={styles.callout}>
        <TriangleAlert size={18} aria-hidden="true" />{t('reviewAssigneeNoAccess')}
      </p>}
      {finished ? <p role="status">{t('reviewAlreadyApproved')}</p> : <form onSubmit={apply}>
        <QueryState query={users}>
          <div className={styles.assignee}>
            <LabeledField control="native" label={t('reviewNewAssignee')}>
              {({ id }) => <FilterSelect id={id} label={t('reviewNewAssignee')} value={selected} onChange={value => {
                setSelected(value);
                commandId.current = null;
                if (!conflict) save.reset();
              }} options={[
                { value: '', label: t('reviewSelectAssignee') },
                { value: 'unassigned', label: t('reviewUnassigned') },
                ...options,
              ]} />}
            </LabeledField>
          </div>
          {users.hasNextPage && <button type="button" className="button" disabled={busy || users.isFetchingNextPage}
            onClick={() => { void users.fetchNextPage(); }}>{t('reviewLoadMorePeople')}</button>}
        </QueryState>
        {conflict && <div className={styles.callout} role="alert">
          <span>{t('reviewChanged')}</span>
          <button type="button" className="button" disabled={busy} onClick={() => reload.mutate()}>{t('reviewReload')}</button>
        </div>}
        {reload.isError && <p className="field-error" role="alert">{t('loadFailed')}</p>}
        {save.isError && !conflict && <p className="field-error" role="alert">{
          save.error instanceof ApiError && save.error.status === 400 ? t('reviewAssigneeNoAccess') : t('reviewSaveFailed')
        }</p>}
        <div className="office-dialog-actions">
          <button type="button" className="button" disabled={busy} onClick={onClose}>{t('cancel')}</button>
          <button type="submit" className="button button-primary" disabled={busy || conflict || !validSelection}>
            {save.isPending ? t('saving') : t('reviewReassignAction')}
          </button>
        </div>
      </form>}
    </div>
  </OfficeDialog>;
}
