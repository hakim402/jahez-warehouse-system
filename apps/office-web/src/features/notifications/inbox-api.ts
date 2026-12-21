import { useInfiniteQuery, type InfiniteData } from '@tanstack/react-query';
import { authenticatedJson, useSession } from '../../app/session';
import { queryClient } from '../../app/query-client';
import { installationUuid } from '../../app/installation-id';

export type StaffNotification = {
  id: string; warehouseId: string; reviewId: string | null; fileId?: string | null; issueId: string | null; revision: number;
  kind: 'submitted' | 'returned' | 'replied' | 'approved' | 'reassigned' | 'unread' | 'overdue' | 'worker_document';
  createdAt: string; openedAt: string | null;
};
type InboxPage = { items: StaffNotification[]; nextCursor: string | null };

export function inboxKey(sessionId: string | undefined) {
  return ['staff-inbox', sessionId] as const;
}

export function useInbox() {
  const { session } = useSession();
  return useInfiniteQuery({
    queryKey: inboxKey(session?.sessionId), enabled: Boolean(session),
    initialPageParam: '', refetchOnMount: 'always', refetchOnWindowFocus: 'always',
    queryFn: ({ pageParam, signal }) => authenticatedJson<InboxPage>(
      '/staff/inbox' + (pageParam ? '?after=' + encodeURIComponent(pageParam) : ''), { signal }),
    getNextPageParam: (page, _pages, _param, cursors) => page.nextCursor && !cursors.includes(page.nextCursor) ? page.nextCursor : undefined,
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
  return authenticatedJson<StaffNotification>('/staff/inbox/' + encodeURIComponent(id), { signal });
}

export function openNotification(id: string, signal?: AbortSignal) {
  return authenticatedJson<StaffNotification>('/staff/inbox/' + encodeURIComponent(id) + '/open', { method: 'PATCH', signal });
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
