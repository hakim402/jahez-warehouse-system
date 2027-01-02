import { Body, Controller, ForbiddenException, Get, Header, HttpCode, Param, Post, RawBodyRequest, Req, UseGuards } from '@nestjs/common';
import type { Request } from 'express';
import { Webhook } from 'svix';
import { AuthGuard } from '../tenancy/auth.guard';
import { type AuthenticatedRequest, isUuid } from '../tenancy/types';
import { DocumentEmailService } from './document-email.service';

@Controller('warehouses/:warehouseId')
@UseGuards(AuthGuard)
export class DocumentEmailController {
  constructor(private readonly mail: DocumentEmailService) {}

  @Get('receipts/:id/email')
  @Header('Cache-Control', 'private, no-store')
  receiptStatus(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('id') id: string) {
    return this.mail.receiptStatus(req.user!, warehouse, id);
  }

  @Post('receipts/:id/email/send')
  @HttpCode(200)
  @Header('Cache-Control', 'private, no-store')
  sendReceipt(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('id') id: string,
    @Body('recipient') recipient: unknown) {
    return this.mail.sendReceipt(req.user!, warehouse, id, recipient);
  }

  @Post('receipts/:id/email')
  @HttpCode(200)
  @Header('Cache-Control', 'private, no-store')
  recover(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('id') id: string,
    @Body('recipient') recipient: unknown) {
    return this.mail.recoverReceipt(req.user!, warehouse, id, recipient);
  }

  @Get('expenses/:id/documents/:job/email')
  @Header('Cache-Control', 'private, no-store')
  expenseStatus(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('id') id: string,
    @Param('job') job: string) { return this.mail.expenseStatus(req.user!,warehouse,id,job); }

  @Post('expenses/:id/documents/:job/email')
  @HttpCode(200)
  @Header('Cache-Control', 'private, no-store')
  sendExpense(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('id') id: string,
    @Param('job') job: string, @Body('recipient') recipient: unknown) {
    return this.mail.sendExpense(req.user!,warehouse,id,job,recipient);
  }

  @Get('orders/:id/expense-documents/:job/email')
  orderExpenseStatus(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('id') id: string, @Param('job') job: string) {
    return this.mail.orderExpenseStatus(req.user!,warehouse,id,job);
  }

  @Post('orders/:id/expense-documents/:job/email')
  @HttpCode(200)
  sendOrderExpenses(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('id') id: string, @Param('job') job: string, @Body('recipient') recipient: unknown) {
    return this.mail.sendOrderExpenses(req.user!,warehouse,id,job,recipient);
  }

  @Get('orders/:id/workbooks/:job/email')
  @Header('Cache-Control', 'private, no-store')
  orderStatus(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('id') id: string,
    @Param('job') job: string) {
    return this.mail.orderStatus(req.user!, warehouse, id, job);
  }

  @Post('orders/:id/workbooks/:job/email')
  @HttpCode(200)
  @Header('Cache-Control', 'private, no-store')
  sendOrder(@Req() req: AuthenticatedRequest, @Param('warehouseId') warehouse: string, @Param('id') id: string,
    @Param('job') job: string, @Body('recipient') recipient: unknown) {
    return this.mail.sendOrder(req.user!, warehouse, id, job, recipient);
  }
}

@Controller('webhooks/resend')
export class DocumentEmailWebhookController {
  constructor(private readonly mail: DocumentEmailService) {}

  @Post()
  @HttpCode(200)
  async callback(@Req() request: RawBodyRequest<Request>) {
    const secret = process.env.DOCUMENT_EMAIL_WEBHOOK_SECRET?.trim();
    if (!secret || !request.rawBody) throw new ForbiddenException('Webhook verification failed');
    let event: { type?: string; data?: { email_id?: unknown } } | null;
    try {
      const payload = request.rawBody.toString('utf8');
      new Webhook(secret).verify(payload, {
        'svix-id': request.get('svix-id') ?? '',
        'svix-timestamp': request.get('svix-timestamp') ?? '',
        'svix-signature': request.get('svix-signature') ?? '',
      });
      event = JSON.parse(payload);
    } catch {
      throw new ForbiddenException('Webhook verification failed');
    }
    const id = event?.data?.email_id;
    if (isUuid(id) && event?.type === 'email.delivered') await this.mail.recordEvent(id, 'delivered');
    if (isUuid(id) && ['email.bounced', 'email.failed', 'email.suppressed'].includes(event?.type ?? '')) {
      await this.mail.recordEvent(id, 'failed');
    }
    return { received: true };
  }
}
