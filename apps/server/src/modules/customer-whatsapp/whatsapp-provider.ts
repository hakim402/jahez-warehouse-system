import { Injectable } from '@nestjs/common';

export type Outcome =
  | { status: 'accepted'; messageId: string }
  | { status: 'retry' | 'failed' | 'uncertain'; code?: number; delay?: number };

export type Sender = { provider: 'meta' | 'simulated'; senderId: string };
type Credentials = {
  version: string; senderId: string; token: string; template: string; language: string;
};

const transientCodes = new Set([4, 17, 32, 613, 130429, 131056]);
const isId = (value: unknown): value is string => typeof value === 'string' && /^wamid\.[\w+/=.-]{1,500}$/.test(value);
export const isProviderMessageId = isId;

@Injectable()
export class WhatsAppProvider {
  private readonly version = process.env.WHATSAPP_GRAPH_VERSION;
  private readonly senderId = process.env.WHATSAPP_PHONE_NUMBER_ID;
  private readonly accountId = process.env.WHATSAPP_BUSINESS_ACCOUNT_ID;
  private readonly token = process.env.WHATSAPP_ACCESS_TOKEN;
  private readonly template = process.env.WHATSAPP_TEMPLATE_NAME;
  private readonly language = process.env.WHATSAPP_TEMPLATE_LANGUAGE;
  readonly appSecret = process.env.WHATSAPP_APP_SECRET;
  readonly verifyToken = process.env.WHATSAPP_VERIFY_TOKEN;

  sender(): Sender | null {
    return process.env.WHATSAPP_ENABLED === 'true' && this.credentials()
      ? { provider: 'meta', senderId: this.senderId! } : null;
  }

  matchesWebhook(accountId: unknown, senderId: unknown): boolean {
    return Boolean(this.accountId && this.senderId && accountId === this.accountId && senderId === this.senderId);
  }

  private credentials(): Credentials | null {
    const { version, senderId, accountId, token, template, language } = this;
    if (!version || !/^v\d{1,3}\.0$/.test(version) || !senderId || !/^\d{3,30}$/.test(senderId) ||
        !accountId || !/^\d{3,30}$/.test(accountId) || !token || !template || !/^[a-z0-9_]{1,512}$/.test(template) ||
        !language || !/^[a-z]{2,3}(?:_[A-Z]{2})?$/.test(language) || !this.appSecret || !this.verifyToken) return null;
    return { version, senderId, token, template, language };
  }

  async upload(pdf: Buffer, fileName: string): Promise<{ mediaId: string } | Exclude<Outcome, { status: 'accepted' }>> {
    const c = this.credentials();
    if (!c || !this.sender()) return { status: 'failed' };
    try {
      const form = new FormData();
      form.append('messaging_product', 'whatsapp');
      form.append('type', 'application/pdf');
      form.append('file', new Blob([new Uint8Array(pdf)], { type: 'application/pdf' }), fileName);
      const response = await this.post(c, 'media', form);
      const payload = await response.json();
      if (response.ok && typeof payload.id === 'string' && /^\d{3,50}$/.test(payload.id)) return { mediaId: payload.id };
      return rejection(response, payload, true);
    } catch {
      // Retrying media upload can create another provider media object, but cannot send a message.
      return { status: 'retry' };
    }
  }

  async send(input: { number: string; reference: string; attemptId: string; mediaId: string; fileName: string }): Promise<Outcome> {
    const c = this.credentials();
    if (!c || !this.sender()) return { status: 'failed' };
    try {
      const response = await this.post(c, 'messages', JSON.stringify({
        messaging_product: 'whatsapp',
        recipient_type: 'individual',
        to: input.number.slice(1),
        type: 'template',
        biz_opaque_callback_data: input.attemptId,
        template: {
          name: c.template,
          language: { code: c.language },
          components: [
            { type: 'header', parameters: [{ type: 'document', document: { id: input.mediaId, filename: input.fileName } }] },
            { type: 'body', parameters: [{ type: 'text', text: input.reference }] },
          ],
        },
      }));
      const payload = await response.json().catch(() => ({}));
      if (response.ok) {
        const id = payload.messages?.[0]?.id;
        return isId(id) ? { status: 'accepted', messageId: id } : { status: 'uncertain' };
      }
      return rejection(response, payload, false);
    } catch {
      // A timeout or connection break after POST can hide an accepted send.
      return { status: 'uncertain' };
    }
  }

  private post(c: Credentials, endpoint: 'media' | 'messages', body: FormData | string) {
    return fetch(`https://graph.facebook.com/${c.version}/${c.senderId}/${endpoint}`, {
      method: 'POST', redirect: 'error', body,
      headers: { Authorization: `Bearer ${c.token}`, ...(typeof body === 'string' ? { 'Content-Type': 'application/json' } : {}) },
      signal: AbortSignal.timeout(15_000),
    });
  }
}

function rejection(response: Response, payload: { error?: { code?: number } }, upload: boolean): Exclude<Outcome, { status: 'accepted' }> {
  const code = Number.isInteger(payload?.error?.code) ? payload.error?.code : undefined;
  if (response.status === 429 || (response.status >= 400 && response.status < 500 && response.status !== 408 &&
      code !== undefined && transientCodes.has(code)) ||
      (upload && (response.status >= 500 || response.status === 408))) {
    const header = response.headers.get('Retry-After');
    const seconds = header && /^\d+$/.test(header) ? Number(header) :
      header ? Math.ceil((Date.parse(header) - Date.now()) / 1000) : NaN;
    return { status: 'retry', code, delay: Number.isFinite(seconds) ? Math.max(1, seconds) : undefined };
  }
  if (!upload && (response.status >= 500 || response.status === 408 || code === undefined)) {
    return { status: 'uncertain', code };
  }
  return { status: 'failed', code };
}
