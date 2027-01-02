import { Inject, Injectable, Logger, OnModuleDestroy, UnauthorizedException } from '@nestjs/common';
import { Server as HttpServer } from 'node:http';
import { Client } from 'pg';
import { Server } from 'socket.io';
import { WarehouseChange } from '../sync/warehouse-change';
import { DatabaseService } from '../../platform/database.service';
import { AuthenticatedSession, SessionAuthService } from '../tenancy/session-auth.service';
import { SERVER_CONFIG, ServerConfig } from '../../platform/server-config';
import { isUserRole, isUuid } from '../tenancy/types';

type SubscriptionReply = { ok: true; warehouseId: string } | { ok: false; error: string };

// Cost-bearing updates must not reach worker sockets sharing the warehouse room.
const OFFICE_ONLY_ACTIONS = new Set<string>(['expense.recorded', 'expense.updated', 'expense.deleted', 'expense.restored']);

@Injectable()
export class RealtimeService implements OnModuleDestroy {
  private readonly logger = new Logger(RealtimeService.name);
  private io: Server | null = null;

  private staffListener: Client | null = null;
  private staffReconnect: ReturnType<typeof setTimeout> | undefined;
  private stopping = false;

  constructor(
    private readonly sessions: SessionAuthService, private readonly database: DatabaseService,
    @Inject(SERVER_CONFIG) private readonly config: ServerConfig,
  ) {}

  attach(server: HttpServer) {
    this.io = new Server(server);
    this.io.use(async (socket, next) => {
      try {
        socket.data.session = await this.sessions.authenticate(socket.handshake.auth?.token);
        next();
      } catch {
        next(new Error('Unauthorized'));
      }
    });
    this.io.on('connection', (socket) => {
      const session: AuthenticatedSession = socket.data.session;
      void socket.join(this.staffRoom(session.user.tenantId, session.user.id));
      socket.on('subscribe', async (payload: unknown, ack?: unknown) => {
        if (ack !== undefined && typeof ack !== 'function') return;
        const reply = ack as ((result: SubscriptionReply) => void) | undefined;
        try {
          const warehouseId = subscriptionWarehouseId(payload);
          if (!warehouseId) {
            reply?.({ ok: false, error: 'Malformed warehouse id' });
            return;
          }
          const current = await this.sessions.revalidate(session, warehouseId);
          if (!current.warehouseId) {
            reply?.({ ok: false, error: 'Warehouse access denied' });
            return;
          }
          await socket.join(this.room(current.user.tenantId, current.warehouseId));
          reply?.({ ok: true, warehouseId: current.warehouseId });
        } catch (error) {
          const unauthorized = error instanceof UnauthorizedException;
          if (!unauthorized) this.logger.warn('Warehouse subscription failed');
          reply?.({ ok: false, error: unauthorized ? 'Unauthorized' : 'Warehouse subscription unavailable' });
          if (unauthorized) socket.disconnect(true);
        }
      });
    });
    void this.listenForStaffSignals();
  }

  publish(change: WarehouseChange) {
    if (!this.io) return;
    // Committed changes remain available from sync even if live delivery fails.
    const io = this.io;
    this.database.afterCommit(() => {
      void this.deliver(io, change).catch(() => this.logger.warn('Warehouse update delivery failed'));
    });
  }

  async onModuleDestroy() {
    this.stopping = true;
    clearTimeout(this.staffReconnect);
    await this.staffListener?.end();
    await this.io?.close();
  }

  private async listenForStaffSignals() {
    if (this.stopping || this.staffListener) return;
    const connection = new Client({
      connectionString: this.config.databaseUrl, connectionTimeoutMillis: this.config.databaseTimeoutMs,
    });
    this.staffListener = connection;
    const reconnect = () => {
      if (this.staffListener !== connection) return;
      this.staffListener = null;
      if (this.stopping) return;
      this.logger.warn('Staff inbox live connection interrupted');
      this.staffReconnect = setTimeout(() => void this.listenForStaffSignals(), 5000);
      this.staffReconnect.unref();
    };
    connection.on('error', reconnect);
    connection.on('end', reconnect);
    connection.on('notification', message => {
      if (message.channel !== 'jahez_staff_inbox' || !message.payload) return;
      void this.deliverStaffSignal(message.payload).catch(() => this.logger.warn('Staff inbox live signal failed'));
    });
    try {
      await connection.connect();
      await connection.query('LISTEN jahez_staff_inbox');
    } catch {
      reconnect();
      await connection.end().catch(() => undefined);
    }
  }

  private async deliverStaffSignal(payload: string) {
    const { id, tenant_id, warehouse_id, recipient_id, recipient_role } = JSON.parse(payload);
    if (![id, tenant_id, warehouse_id, recipient_id].every(isUuid) || !isUserRole(recipient_role)) return;
    const sockets = await this.io?.in(this.staffRoom(tenant_id, recipient_id)).fetchSockets() ?? [];
    if (!sockets.length) return;
    const notice = await this.database.query<{ current: boolean }>('SELECT staff_signal_is_current($1, $2, $3, $4, $5) AS current',
      [id, tenant_id, warehouse_id, recipient_id, recipient_role]);
    if (!notice.rows[0]?.current) return;
    await Promise.all(sockets.map(async socket => {
      try {
        const current = await this.sessions.revalidate(socket.data.session, warehouse_id);
        if (current.warehouseId === warehouse_id && current.user.id === recipient_id &&
            current.user.tenantId === tenant_id && current.user.role === recipient_role) {
          socket.emit('staff.inbox', { notificationId: id });
        }
      } catch (error) {
        if (error instanceof UnauthorizedException) socket.disconnect(true);
        else this.logger.warn('Staff inbox recipient could not be revalidated');
      }
    }));
  }

  private staffRoom(tenantId: string, recipientId: string) {
    return `staff:${tenantId}:${recipientId}`;
  }

  private async deliver(io: Server, change: WarehouseChange) {
    const room = this.room(change.tenantId, change.warehouseId);
    const sockets = await io.in(room).fetchSockets();
    await Promise.all(sockets.map(async (socket) => {
      const session: AuthenticatedSession = socket.data.session;
      try {
        const current = await this.sessions.revalidate(session, change.warehouseId);
        if (current.warehouseId !== change.warehouseId || current.user.tenantId !== change.tenantId) {
          await socket.leave(room);
          return;
        }
        if (OFFICE_ONLY_ACTIONS.has(change.action) && current.user.role === 'worker') return;
        socket.emit(change.action, change.payload);
      } catch (error) {
        if (!(error instanceof UnauthorizedException)) this.logger.warn('Warehouse subscription could not be revalidated');
        socket.disconnect(true);
      }
    }));
  }

  private room(tenantId: string, warehouseId: string) {
    return `tenant:${tenantId}:warehouse:${warehouseId}`;
  }
}

function subscriptionWarehouseId(payload: unknown): string | null {
  if (typeof payload !== 'object' || payload === null || !('warehouseId' in payload)) return null;
  return isUuid(payload.warehouseId) ? payload.warehouseId : null;
}
