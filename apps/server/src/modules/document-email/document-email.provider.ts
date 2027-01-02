import { renderPurchaseOrderEmail } from './purchase-order-email';
import { Injectable } from '@nestjs/common';
import { createHostingerTransport, type HostingerSmtpConfig } from '../../platform/hostinger-smtp';
import { normalizeSignInEmail } from '../auth/sign-in-email';
import { isUuid } from '../tenancy/types';

export type EmailTransport = 'resend' | 'hostinger';
export type DocumentEmailKind = 'receipt_voucher' | 'purchase_order' | 'purchase_order_pdf' | 'expense_pdf' | 'order_expenses_pdf';
export type EmailOutcome =
  | { status: 'accepted'; id: string | null }
  | { status: 'queued' | 'failed' | 'uncertain'; reason: string };

function hostingerMailbox(): HostingerSmtpConfig | undefined {
  const user = normalizeSignInEmail(process.env.ACCOUNT_EMAIL_SMTP_USER);
  const password = process.env.ACCOUNT_EMAIL_SMTP_PASSWORD;
  if (user && password?.trim()) return { user, password };
}

@Injectable()
export class DocumentEmailProvider {
  get transport(): EmailTransport | undefined {
    const value = process.env.DOCUMENT_EMAIL_PROVIDER?.trim() || 'resend';
    if (value === 'resend' || value === 'hostinger') return value;
  }

  get available() {
    if (process.env.DOCUMENT_EMAIL_ENABLED !== 'true') return false;
    if (this.transport === 'hostinger') return Boolean(hostingerMailbox());
    return this.transport === 'resend' &&
      Boolean(process.env.ACCOUNT_EMAIL_RESEND_KEY?.trim() && process.env.ACCOUNT_EMAIL_FROM?.trim() &&
        process.env.DOCUMENT_EMAIL_WEBHOOK_SECRET?.trim());
  }

  supports(kind: DocumentEmailKind) {
    return this.available && (kind === 'receipt_voucher' || kind === 'purchase_order_pdf' || kind === 'expense_pdf' || kind === 'order_expenses_pdf' || this.transport === 'resend');
  }

  async send(to: string, kind: DocumentEmailKind, fileName: string, bytes: Buffer, key: string): Promise<EmailOutcome> {
    if (!this.supports(kind)) return { status: 'queued', reason: 'sending_disabled' };
    const purchaseOrder = kind === 'purchase_order' || kind === 'purchase_order_pdf';
    const expense = kind === 'expense_pdf' || kind === 'order_expenses_pdf';
    const subject = expense ? 'Jahez expense statement' : purchaseOrder ? 'Jahez purchase order' : 'Jahez goods receipt';
    let markup: Awaited<ReturnType<typeof renderPurchaseOrderEmail>> | undefined;
    try { if (purchaseOrder || expense) markup = await renderPurchaseOrderEmail(fileName,expense); }
    catch { return { status: 'queued', reason: 'document_unavailable' }; }
    const text = markup?.text ?? (purchaseOrder ? 'Please find your purchase order attached.\n\nJahez' :
      'Please find the approved goods receipt for your delivery attached.\n\nJahez');
    if (this.transport === 'hostinger') {
      const mailbox = hostingerMailbox();
      if (!mailbox) return { status: 'queued', reason: 'sending_disabled' };
      try {
        const smtp = createHostingerTransport(mailbox);
        const info = await smtp.sendMail({
          from: { name: 'Jahez', address: mailbox.user }, to: { name: '', address: to }, subject, text, ...(markup && { html: markup.html }),
          messageId: `<jahez-receipt.${key}@${mailbox.user.split('@')[1]}>`,
          attachments: [{ filename: fileName, content: bytes, contentType: 'application/pdf' }, ...(markup?.inlineImages ?? [])],
        });
        if (info.accepted.length === 1) return { status: 'accepted', id: null };
        return { status: 'uncertain', reason: 'provider_response_unknown' };
      } catch (error) {
        // Explicit SMTP rejections are safe to classify. A disconnect can hide acceptance after DATA.
        const code: unknown = (error as { responseCode?: unknown } | null)?.responseCode;
        if (typeof code === 'number' && code >= 400 && code < 500) {
          return { status: 'queued', reason: 'provider_retry' };
        }
        if (typeof code === 'number' && code >= 500 && code < 600) {
          return { status: 'failed', reason: 'provider_rejected' };
        }
        return { status: 'uncertain', reason: 'provider_response_unknown' };
      }
    }
    try {
      const response = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer ' + process.env.ACCOUNT_EMAIL_RESEND_KEY!.trim(),
          'Content-Type': 'application/json',
          'Idempotency-Key': 'jahez-document/' + key,
        },
        body: JSON.stringify({
          from: process.env.ACCOUNT_EMAIL_FROM!.trim(), to: [to],
          subject, text, ...(markup && { html: markup.html }),
          attachments: [{ filename: fileName, content: bytes.toString('base64') }, ...(markup?.inlineImages.map(image => ({
            filename: image.filename, content: image.content.toString('base64'), content_type: image.contentType, content_id: image.cid,
          })) ?? [])],
        }),
        signal: AbortSignal.timeout(12_000), redirect: 'error',
      });
      if (response.ok) {
        const result: unknown = await response.json();
        const id = (result as { id?: unknown } | null)?.id;
        return isUuid(id) ? { status: 'accepted', id } : { status: 'queued', reason: 'provider_response_unknown' };
      }
      await response.body?.cancel();
      if (response.status === 429) return { status: 'queued', reason: 'provider_retry' };
      if (response.status === 408 || response.status === 409 || response.status >= 500) {
        return { status: 'queued', reason: 'provider_response_unknown' };
      }
      return { status: 'failed', reason: 'provider_rejected' };
    } catch {
      return { status: 'queued', reason: 'provider_response_unknown' };
    }
  }
}
