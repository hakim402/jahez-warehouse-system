import { useEffect, useState } from 'react';
import { useLocation, useNavigate } from 'react-router';
import { currentSessionId, useSession } from './session';
import { type AssignedWarehouse, useWorkspace } from './workspace-preferences';
import type { ActiveWarehouse } from './use-active-warehouse';
import { warehouseLanding } from './workspace-routes';

const selectionKey = 'jahez.office.warehouse';
const configuredId = import.meta.env.VITE_DEFAULT_WAREHOUSE_ID?.trim();

function readSelection(sessionId: string | undefined) {
  try {
    const selected = JSON.parse(sessionStorage.getItem(selectionKey) ?? 'null');
    if (selected?.sessionId === sessionId && typeof selected?.id === 'string') return selected.id as string;
  } catch {
    // A disabled or unreadable store falls back to the workspace default.
  }
}

function writeSelection(sessionId: string, id: string) {
  try {
    sessionStorage.setItem(selectionKey, JSON.stringify({ sessionId, id }));
  } catch {
    // The selection remains available until the page reloads.
  }
}

export function useWorkspaceWarehouse() {
  const { session } = useSession();
  const sessionId = session?.sessionId;
  const location = useLocation();
  const navigate = useNavigate();
  const workspace = useWorkspace();
  const [selection, setSelection] = useState(() => ({ sessionId, id: readSelection(sessionId) }));
  const warehouses = workspace.isError ? [] : workspace.data?.warehouses ?? [];
  const fromLink = warehouses.find(warehouse => warehouse.id === location.state?.workspaceWarehouseId)?.id;
  const current = fromLink ?? (selection.sessionId === sessionId ? selection.id : readSelection(sessionId));
  const warehouse = [current, workspace.data?.defaultWarehouseId, configuredId]
    .map(id => warehouses.find(option => option.id === id))
    .find(Boolean) ?? warehouses[0];

  useEffect(() => {
    if (!fromLink || !sessionId) return;
    setSelection({ sessionId, id: fromLink });
    writeSelection(sessionId, fromLink);
    void navigate({ pathname: location.pathname, search: location.search, hash: location.hash }, { replace: true, state: null });
  }, [fromLink, location.pathname, location.search, location.hash, navigate, sessionId]);

  function switchWarehouse(next: AssignedWarehouse) {
    if (!sessionId || currentSessionId() !== sessionId || !warehouses.some(item => item.id === next.id)) return;
    setSelection({ sessionId, id: next.id });
    writeSelection(sessionId, next.id);
    const landing = warehouseLanding(location.pathname);
    const params = new URLSearchParams(location.search);
    if (landing !== location.pathname || params.has('warehouseId')) {
      void navigate({ pathname: landing, search: '' });
    }
  }

  const scope: ActiveWarehouse = {
    configuredId: warehouse?.id,
    warehouse,
    title: workspace.isError ? 'warehouseUnavailable' : workspace.isPending ? 'loadingWarehouse' : 'noWarehouse',
    message: workspace.isError ? 'warehouseError' : !warehouse && !workspace.isPending ? 'noWarehouseHelp' : undefined,
    retry: workspace.isError ? () => { void workspace.refetch(); } : undefined,
  };
  return { scope, warehouses, switchWarehouse };
}
