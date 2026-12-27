import { Body, Controller, ForbiddenException, Get, Header, Headers, HttpCode, Param, Post, Put, Query, RawBodyRequest, Req, UseGuards } from '@nestjs/common';
import { createHmac, timingSafeEqual } from 'node:crypto';
import type { Request } from 'express';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest, isUuid } from '../tenancy/types';
import { ProviderEvent, WhatsAppDeliveryService } from './whatsapp-delivery.service';
import { isProviderMessageId, WhatsAppProvider } from './whatsapp-provider';

@Controller('warehouses/:warehouseId')
@UseGuards(AuthGuard)
export class WhatsAppOfficeController {
  constructor(private readonly delivery: WhatsAppDeliveryService) {}

  @Get('receipts/:receiptId/whatsapp')
  @Header('Cache-Control', 'private, no-store')
  status(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('receiptId') receipt: string) {
    return this.delivery.status(req.user!, warehouse, receipt);
  }

  @Get('receipts/:receiptId/whatsapp/manual')
  @Header('Cache-Control', 'private, no-store')
  manualStatus(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('receiptId') receipt: string) {
    return this.delivery.manualShare(req.user!, warehouse, receipt);
  }

  @Post('receipts/:receiptId/whatsapp/manual')
  @HttpCode(200)
  @Header('Cache-Control', 'private, no-store')
  confirmShare(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('receiptId') receipt: string,
    @Body() input: Record<string, unknown>) {
    return this.delivery.manualShare(req.user!, warehouse, receipt, input ?? {});
  }

  @Post('receipt-reviews/:reviewId/whatsapp-consent/lookup')
  @HttpCode(200)
  @Header('Cache-Control', 'private, no-store')
  lookupConsent(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('reviewId') review: string,
    @Body() input: Record<string, unknown>,
  ) {
    return this.delivery.lookupConsent(req.user!, warehouse, review, input?.number);
  }

  @Put('receipt-reviews/:reviewId/whatsapp-consent')
  consent(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('reviewId') review: string,
    @Body() input: Record<string, unknown>,
  ) {
    return this.delivery.consent(req.user!, warehouse, review, input ?? {});
  }

  @Post('receipts/:receiptId/whatsapp/recover')
  @HttpCode(200)
  recover(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('receiptId') receipt: string,
    @Body() input: Record<string, unknown>,
  ) {
    return this.delivery.recover(req.user!, warehouse, receipt, input ?? {});
  }
}

@Controller('webhooks/whatsapp')
export class WhatsAppWebhookController {
  constructor(private readonly delivery: WhatsAppDeliveryService, private readonly provider: WhatsAppProvider) {}

  @Get()
  @Header('Content-Type', 'text/plain')
  verify(@Query('hub.mode') mode: unknown, @Query('hub.verify_token') token: unknown, @Query('hub.challenge') challenge: unknown) {
    const expected = this.provider.verifyToken;
    if (!expected || typeof token !== 'string' || !equal(token, expected) || mode !== 'subscribe' ||
        typeof challenge !== 'string' || !/^\d{1,30}$/.test(challenge)) throw new ForbiddenException('Webhook verification failed');
    return challenge;
  }

  @Post()
  @HttpCode(200)
  async callback(@Req() req: RawBodyRequest<Request>, @Headers('x-hub-signature-256') signature?: string) {
    const secret = this.provider.appSecret;
    if (!secret || !req.rawBody || typeof signature !== 'string' || !/^sha256=[a-f0-9]{64}$/i.test(signature)) {
      throw new ForbiddenException('Webhook signature verification failed');
    }
    const expected = createHmac('sha256', secret).update(req.rawBody).digest('hex');
    if (!equal(signature.slice(7).toLowerCase(), expected)) throw new ForbiddenException('Webhook signature verification failed');
    await this.delivery.callback(events(req.body, this.provider));
    return { received: true };
  }
}

function equal(a: string, b: string) {
  const x = Buffer.from(a), y = Buffer.from(b);
  return x.length === y.length && timingSafeEqual(x, y);
}

function records(value: unknown): Record<string, unknown>[] {
  return Array.isArray(value) ? value.filter((v): v is Record<string, unknown> => v !== null && typeof v === 'object') : [];
}

function events(body: unknown, provider: WhatsAppProvider): ProviderEvent[] {
  if (!body || typeof body !== 'object') return [];
  const envelope = body as Record<string, unknown>;
  if (envelope.object !== 'whatsapp_business_account') return [];
  const output: ProviderEvent[] = [];
  for (const entry of records(envelope.entry)) {
    for (const change of records(entry.changes)) {
      if (change.field !== 'messages' || typeof change.value !== 'object' || !change.value) continue;
      const value = change.value as { metadata?: { phone_number_id?: unknown }; statuses?: unknown };
      const sender = value.metadata?.phone_number_id;
      if (typeof sender !== 'string' || !provider.matchesWebhook(entry.id, sender)) continue;
      for (const row of records(value.statuses)) {
        const { id, status, timestamp, biz_opaque_callback_data: opaque } = row;
        if (!isProviderMessageId(id) || typeof status !== 'string' || !['sent', 'delivered', 'read', 'failed'].includes(status) ||
            typeof timestamp !== 'string' || !/^\d{1,12}$/.test(timestamp)) continue;
        const first = records(row.errors)[0]?.code;
        output.push({ sender, messageId: id, status, time: Number(timestamp), attemptId: isUuid(opaque) ? opaque : null,
          code: typeof first === 'number' && Number.isInteger(first) && first >= 0 && first <= 2147483647 ? first : null });
      }
    }
  }
  return output;
}
