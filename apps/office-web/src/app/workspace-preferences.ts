import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { Language } from './i18n';
import { authenticatedJson, currentSessionId, useSession } from './session';

export const startPages = {
  dashboard: { to: '/', label: 'dashboard' },
  orders: { to: '/orders', label: 'purchaseOrders' },
  receiving: { to: '/receiving', label: 'receiving' },
  reviews: { to: '/review-queue', label: 'reviewQueue' },
  inventory: { to: '/inventory', label: 'inventory' },
  dispatch: { to: '/dispatch', label: 'dispatch' },
  inbox: { to: '/inbox', label: 'staffInbox' },
} as const;

export type Preferences = {
  defaultWarehouseId: string | null;
  startPage: keyof typeof startPages | null;
  language: Language | null;
  browserAlerts: boolean | null;
};

export type AssignedWarehouse = { id: string; tenantId: string; name: string; code: string };
export type Workspace = Preferences & { warehouses: AssignedWarehouse[] };

const workspacePath = '/auth/workspace';
const workspaceKey = (sessionId: string | undefined) => ['office-workspace', sessionId] as const;

export function useWorkspace() {
  const { session, restoring } = useSession();
  return useQuery({
    queryKey: workspaceKey(session?.sessionId),
    queryFn: ({ signal }) => authenticatedJson<Workspace>(workspacePath, { signal }),
    enabled: Boolean(session && !restoring),
    refetchInterval: 30_000,
    refetchOnWindowFocus: 'always',
  });
}

export function useSaveWorkspace() {
  const { session } = useSession();
  const sessionId = session?.sessionId;
  const cache = useQueryClient();
  return useMutation({
    mutationFn: (change: Partial<Preferences>) =>
      authenticatedJson<Workspace>(workspacePath, { method: 'PATCH', json: change }),
    onSuccess: async (workspace) => {
      if (sessionId !== currentSessionId()) return;
      cache.setQueryData(workspaceKey(sessionId), workspace);
      await cache.invalidateQueries({ queryKey: workspaceKey(sessionId) });
    },
    onError: async () => {
      if (sessionId === currentSessionId()) await cache.invalidateQueries({ queryKey: workspaceKey(sessionId) });
    },
  });
}
