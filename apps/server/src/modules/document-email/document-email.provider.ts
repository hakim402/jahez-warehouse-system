import { Injectable } from '@nestjs/common';
import { isUuid } from '../tenancy/types';

export type EmailOutcome =
  | { status: 'accepted'; id: string }
  | { status: 'queued' | 'failed' | 'uncertain'; reason: string };

@Injectable()
export class DocumentEmailProvider {
  get available() {
    return process.env.DOCUMENT_EMAIL_ENABLED === 'true' &&
      Boolean(process.env.ACCOUNT_EMAIL_RESEND_KEY?.trim() && process.env.ACCOUNT_EMAIL_FROM?.trim() &&
        process.env.DOCUMENT_EMAIL_WEBHOOK_SECRET?.trim());
  }

  async send(to: string, kind: string, fileName: string, bytes: Buffer, key: string): Promise<EmailOutcome> {
    const purchaseOrder = kind === 'purchase_order';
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
          subject: purchaseOrder ? 'Jahez purchase order' : 'Jahez goods receipt',
          text: purchaseOrder ? 'Please find your purchase order attached.\n\nJahez' :
            'Please find the approved goods receipt for your delivery attached.\n\nJahez',
          attachments: [{ filename: fileName, content: bytes.toString('base64') }],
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
