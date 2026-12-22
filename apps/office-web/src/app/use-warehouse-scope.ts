import { useOutletContext, useSearchParams } from 'react-router';
import { useSession } from './session';
import { useActiveWarehouse, type ActiveWarehouse } from './use-active-warehouse';

export function useWarehouseScope(override?: ActiveWarehouse) {
  const { session } = useSession();
  const configured = useOutletContext<ActiveWarehouse>();
  const active = override ?? configured;
  const warehouseId = active.warehouse?.id;
  const identity = [session?.user.tenantId, session?.user.id, warehouseId ?? null] as const;
  const queryKey = (resource: string, ...parts: readonly unknown[]) => [resource, ...identity, ...parts] as const;
  return {
    active, warehouseId, queryKey,
    canRead: Boolean(warehouseId) || (!active.configuredId && active.title === 'noWarehouse'),
  };
}
export function useOfficeRecordWarehouseScope(allowAssignedTrader = false) {
  const [params] = useSearchParams();
  const { session } = useSession();
  const requestedId = session?.user.role === 'owner' || allowAssignedTrader && session?.user.role === 'trader' ? params.get('warehouseId') : null;
  const requested = useActiveWarehouse(requestedId);
  return useWarehouseScope(requestedId ? requested : undefined);
}
export type WarehouseScope = ReturnType<typeof useWarehouseScope>;
