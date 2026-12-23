import { useInfiniteQuery, useMutation, useQuery, useQueryClient, type InfiniteData } from '@tanstack/react-query';
import { authenticatedJson, useSession } from '../../app/session';
import { queryClient } from '../../app/query-client';
import { installationUuid } from '../../app/installation-id';

export type StaffNotification = {
  id: string; warehouseId: string; reviewId: string | null; fileId?: string | null; dispatchId?: string | null;
  issueId: string | null; revision: number;
  kind: 'submitted' | 'returned' | 'replied' | 'approved' | 'reassigned' | 'unread' | 'overdue' | 'worker_document' | 'message' | 'dispatch';
  createdAt: string; openedAt: string | null;
  subject?: string | null; message?: string | null; senderName?: string | null;
};
export type AttentionCategory = 'receiving' | 'dispatch' | 'imports';
export type AttentionCount = { warehouseId: string; category: AttentionCategory; count: number };
type InboxPage = { items: StaffNotification[]; nextCursor: string | null; unreadCount?: number;
  attention?: AttentionCount[]; attentionThrough?: string };
type Page<T> = { items: T[]; nextCursor: string | null };
export type SentNotification = { id: string; warehouseId: string; recipientName: string; subject: string; message: string; createdAt: string };
type Recipient = { id: string; name: string; role: 'worker' | 'trader' | 'owner' };
export type SendNotification = { warehouseId: string; recipientId: string; subject: string; message: string; clientOperationId: string };

export function inboxKey(sessionId: string | undefined) {
  return ['staff-inbox', sessionId] as const;
}

export function useInbox(view: 'all' | 'unread' = 'all', enabled = true) {
  const { session } = useSession();
  const key = inboxKey(session?.sessionId);
  return useInfiniteQuery({
    queryKey: view === 'all' ? key : [...key, view], enabled: Boolean(session) && enabled,
    initialPageParam: '', refetchOnMount: 'always', refetchOnWindowFocus: 'always', refetchInterval: 30_000,
    queryFn: ({ pageParam, signal }) => authenticatedJson<InboxPage>('/staff/inbox?' +
      new URLSearchParams({ ...(pageParam ? { after: pageParam } : {}), includeMessages: '1', ...(view === 'unread' ? { unread: '1' } : {}) }), { signal }),
    getNextPageParam: (page, _pages, _param, cursors) => page.nextCursor && !cursors.includes(page.nextCursor) ? page.nextCursor : undefined,
  });
}

export function useSentNotifications(enabled: boolean) {
  const { session } = useSession();
  return useInfiniteQuery({
    queryKey: [...inboxKey(session?.sessionId), 'sent'],
    enabled: Boolean(session) && enabled,
    initialPageParam: '',
    queryFn: ({ pageParam, signal }) => authenticatedJson<Page<SentNotification>>(
      '/staff/inbox/sent' + (pageParam ? '?after=' + encodeURIComponent(pageParam) : ''), { signal }),
    getNextPageParam: (page, _pages, _param, cursors) => page.nextCursor && !cursors.includes(page.nextCursor) ? page.nextCursor : undefined,
  });
}

export function useNotificationRecipients(warehouseId: string) {
  const { session } = useSession();
  return useQuery({
    queryKey: ['staff-message-recipients', session?.sessionId, warehouseId],
    enabled: Boolean(session && warehouseId),
    queryFn: ({ signal }) => authenticatedJson<{ items: Recipient[] }>(
      '/staff/message-recipients?warehouseId=' + encodeURIComponent(warehouseId), { signal }),
  });
}

export function useNotificationAction() {
  const { session } = useSession();
  const cache = useQueryClient();
  return useMutation({
    mutationFn: (action: { kind: 'readAll' } | { kind: 'read' | 'dismiss'; item: StaffNotification } | { kind: 'send'; body: SendNotification }
      | { kind: 'readAttention'; warehouseId: string; category: AttentionCategory; through: string }) => {
      if (action.kind === 'send') return authenticatedJson('/staff/messages', { method: 'POST', json: action.body });
      if (action.kind === 'readAll') return authenticatedJson('/staff/inbox/read-all', { method: 'PATCH' });
      if (action.kind === 'readAttention') {
        const { warehouseId, category, through } = action;
        return authenticatedJson('/staff/inbox/read-attention', { method: 'PATCH', json: { warehouseId, category, through } });
      }
      if (action.kind === 'read') return openNotification(action.item.id, undefined, action.item.kind === 'message');
      return authenticatedJson('/staff/inbox/' + encodeURIComponent(action.item.id), { method: 'DELETE' });
    },
    onSettled: () => {
      void cache.invalidateQueries({ queryKey: inboxKey(session?.sessionId) });
      void cache.invalidateQueries({ queryKey: ['staff-inbox-item', session?.sessionId] });
      void cache.invalidateQueries({ queryKey: ['import-counts'] });
    },
  });
}

export function inboxItems(pages: InboxPage[] | undefined) {
  const unique = new Map<string, StaffNotification>();
  for (const page of pages ?? []) {
    for (const item of page.items) {
      const previous = unique.get(item.id);
      unique.set(item.id, previous?.openedAt && !item.openedAt ? previous : item);
    }
  }
  return [...unique.values()].sort((a, b) => b.createdAt.localeCompare(a.createdAt) || b.id.localeCompare(a.id));
}

export function getNotification(id: string, signal?: AbortSignal) {
  return authenticatedJson<StaffNotification>('/staff/inbox/' + encodeURIComponent(id) + '?includeMessages=1', { signal });
}

export function openNotification(id: string, signal?: AbortSignal, includeMessages = false) {
  return authenticatedJson<StaffNotification>('/staff/inbox/' + encodeURIComponent(id) + '/open' +
    (includeMessages ? '?includeMessages=1' : ''), { method: 'PATCH', signal });
}

export function markInboxItem(sessionId: string, item: StaffNotification) {
  return queryClient.setQueryData<InfiniteData<InboxPage, string>>(inboxKey(sessionId), data => {
    if (!data) return data;
    const found = data.pages.some(page => page.items.some(notice => notice.id === item.id));
    return { ...data, pages: data.pages.map((page, index) => ({
      ...page, items: found ? page.items.map(notice => notice.id === item.id ? { ...item, openedAt: item.openedAt ?? notice.openedAt } : notice)
        : index === 0 ? [item, ...page.items] : page.items,
    })) };
  });
}

export function fetchInboxSignal(sessionId: string, id: unknown) {
  if (typeof id !== 'string' || !installationUuid.test(id)) return Promise.resolve(undefined);
  return queryClient.fetchQuery({
    queryKey: ['staff-inbox-item', sessionId, id], staleTime: 5_000, gcTime: 60_000,
    queryFn: ({ signal }) => getNotification(id, signal),
  });
}
