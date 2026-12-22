import { BadRequestException, ForbiddenException, Injectable } from '@nestjs/common';
import type { PoolClient } from 'pg';
import { DatabaseService } from '../../platform/database.service';
import { AuthenticatedUser, isOfficeRole, isUuid, type WarehouseSummary } from '../tenancy/types';
import { withLockedOfficeAccount } from './office-account-transaction';

const startPages = ['dashboard', 'orders', 'receiving', 'reviews', 'inventory', 'dispatch', 'inbox'] as const;
const languages = ['en', 'ar', 'zh-Hans'] as const;

interface Preferences {
  defaultWarehouseId: string | null;
  startPage: typeof startPages[number] | null;
  language: typeof languages[number] | null;
  browserAlerts: boolean | null;
}

type Input = Partial<Record<keyof Preferences, unknown>>;

@Injectable()
export class OfficeWorkspaceService {
  constructor(private readonly database: DatabaseService) {}

  get(user: AuthenticatedUser) {
    if (!isOfficeRole(user.role)) throw new ForbiddenException();
    return this.database.withTenant(user.tenantId, user.id, client => this.workspace(client, user));
  }

  update(user: AuthenticatedUser, input: Input) {
    const { startPage, language, browserAlerts } = input;
    const defaultWarehouseId = typeof input.defaultWarehouseId === 'string'
      ? input.defaultWarehouseId.toLowerCase() : input.defaultWarehouseId;
    if (defaultWarehouseId != null && !isUuid(defaultWarehouseId)) throw new BadRequestException('Invalid default warehouse');
    if (startPage != null && !startPages.some(page => page === startPage)) throw new BadRequestException('Invalid start page');
    if (language != null && !languages.some(locale => locale === language)) throw new BadRequestException('Invalid language');
    if (browserAlerts != null && typeof browserAlerts !== 'boolean') throw new BadRequestException('Invalid browser alert preference');

    return withLockedOfficeAccount(this.database, user, async client => {
      const before = await this.workspace(client, user);
      if (defaultWarehouseId != null && !before.warehouses.some(warehouse => warehouse.id === defaultWarehouseId)) {
        throw new ForbiddenException('Warehouse access denied');
      }
      const values = [defaultWarehouseId, startPage, language, browserAlerts];
      const stored = [before.defaultWarehouseId, before.startPage, before.language, before.browserAlerts];
      const next = values.map((value, i) => value === undefined ? stored[i] : value);
      await client.query(
        `INSERT INTO office_workspace_preferences (tenant_id, user_id, default_warehouse_id, start_page, language, browser_alerts)
         VALUES ($1, $2, $3, $4, $5, $6)
         ON CONFLICT (user_id) DO UPDATE SET default_warehouse_id = EXCLUDED.default_warehouse_id,
           start_page = EXCLUDED.start_page, language = EXCLUDED.language, browser_alerts = EXCLUDED.browser_alerts`,
        [user.tenantId, user.id, ...next],
      );
      return this.workspace(client, user);
    });
  }

  private async workspace(client: PoolClient, user: AuthenticatedUser) {
    const { rows: warehouses } = await client.query<WarehouseSummary>(
      `SELECT w.id, w.tenant_id AS "tenantId", w.name, w.code
       FROM memberships m JOIN warehouses w ON (w.id, w.tenant_id) = (m.warehouse_id, m.tenant_id)
       WHERE m.tenant_id = $1 AND m.user_id = $2 ORDER BY w.name, w.id`, [user.tenantId, user.id],
    );
    const { rows: [preferences] } = await client.query<Preferences>(
      `SELECT default_warehouse_id AS "defaultWarehouseId", start_page AS "startPage",
              language, browser_alerts AS "browserAlerts"
       FROM office_workspace_preferences WHERE tenant_id = $1 AND user_id = $2`, [user.tenantId, user.id],
    );
    return {
      warehouses,
      defaultWarehouseId: warehouses.find(warehouse => warehouse.id === preferences?.defaultWarehouseId)?.id ?? null,
      startPage: preferences?.startPage ?? null,
      language: preferences?.language ?? null,
      browserAlerts: preferences?.browserAlerts ?? null,
    };
  }
}
