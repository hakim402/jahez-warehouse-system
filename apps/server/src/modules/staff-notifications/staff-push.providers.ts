import { Injectable } from '@nestjs/common';
import { createPrivateKey } from 'node:crypto';
import { connect } from 'node:http2';
import { sign } from 'jsonwebtoken';
import { sendNotification } from 'web-push';

export type PushProvider = 'apns' | 'xiaomi' | 'web';
export type PushTarget = { token: string; sound?: boolean } | { endpoint: string; keys: { p256dh: string; auth: string } };
export type PushOutcome = 'accepted' | 'expired' | 'failed';
const alert = { title: 'Jahez', body: 'You have a warehouse update.' };
const ttl = 24 * 60 * 60;

@Injectable()
export class StaffPushProviders {
  private readonly apns = credentials('APNS', ['KEY_ID', 'TEAM_ID', 'PRIVATE_KEY', 'TOPIC']);
  private readonly xiaomi = credentials('XIAOMI', ['APP_SECRET', 'PACKAGE', 'CHANNEL_ID', 'TEMPLATE_ID']);
  private readonly web = credentials('WEB_PUSH', ['SUBJECT', 'PUBLIC_KEY', 'PRIVATE_KEY']);
  private readonly sandbox = process.env.STAFF_APNS_SANDBOX === 'true';
  private token?: { value: string; validUntil: number };

  availability() {
    return { apns: Boolean(this.apns), xiaomi: Boolean(this.xiaomi), web: Boolean(this.web), vapidPublicKey: this.web?.PUBLIC_KEY ?? null };
  }

  async send(provider: PushProvider, target: PushTarget, id: string, audible = true): Promise<PushOutcome | 'disabled'> {
    if (provider === 'apns' && this.apns && 'token' in target) return this.sendApns(target.token, id, audible && target.sound !== false);
    if (provider === 'xiaomi' && this.xiaomi && 'token' in target) return this.sendXiaomi(target.token, id, audible && target.sound !== false);
    if (provider === 'web' && this.web && 'endpoint' in target && allowedWebEndpoint(target.endpoint)) {
      try {
        await sendNotification(target, JSON.stringify({ ...alert, notificationId: id }), {
          vapidDetails: { subject: this.web.SUBJECT, publicKey: this.web.PUBLIC_KEY, privateKey: this.web.PRIVATE_KEY },
          TTL: ttl, timeout: 8000, topic: Buffer.from(id.replaceAll('-', ''), 'hex').toString('base64url'),
        });
        return 'accepted';
      } catch (error) {
        const status = (error as { statusCode?: number }).statusCode;
        if (status === 404 || status === 410) return 'expired';
        if (status === undefined || transient(status)) throw new Error('Browser push temporarily unavailable');
        return 'failed';
      }
    }
    return 'disabled';
  }

  private async sendApns(device: string, id: string, audible: boolean): Promise<PushOutcome> {
    const config = this.apns!;
    if (!this.token || this.token.validUntil <= Date.now()) {
      const key = createPrivateKey(config.PRIVATE_KEY.replaceAll('\\n', '\n'));
      this.token = {
        value: sign({}, key, { algorithm: 'ES256', keyid: config.KEY_ID, issuer: config.TEAM_ID }),
        validUntil: Date.now() + 45 * 60_000,
      };
    }
    const authority = this.sandbox ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com';
    const client = connect(authority);
    try {
      const response = await new Promise<{ status: number; body: string }>((resolve, reject) => {
        client.once('error', reject);
        const stream = client.request({
          ':method': 'POST', ':path': '/3/device/' + device,
          authorization: 'bearer ' + this.token!.value,
          'apns-topic': config.TOPIC, 'apns-push-type': 'alert', 'apns-priority': '10',
          'apns-collapse-id': id, 'apns-id': id, 'apns-expiration': String(Math.floor(Date.now() / 1000) + ttl),
          'content-type': 'application/json',
        });
        let status = 0;
        let body = '';
        stream.setEncoding('utf8');
        stream.on('response', headers => { status = Number(headers[':status']); });
        stream.on('data', chunk => { body += chunk; });
        stream.once('error', reject);
        stream.once('end', () => resolve({ status, body }));
        stream.setTimeout(8000, () => { stream.close(); reject(new Error('APNs timed out')); });
        stream.end(JSON.stringify({ aps: { alert, ...(audible ? { sound: 'default' } : {}) }, notificationId: id }));
      });
      if (response.status === 200) return 'accepted';
      if (response.status === 410 || (response.status === 400 && /BadDeviceToken|DeviceTokenNotForTopic/.test(response.body))) return 'expired';
      if (!response.status || transient(response.status)) throw new Error('APNs temporarily unavailable');
      return 'failed';
    } catch {
      throw new Error('APNs temporarily unavailable');
    } finally {
      client.destroy();
    }
  }

  private async sendXiaomi(device: string, id: string, audible: boolean): Promise<PushOutcome> {
    const config = this.xiaomi!;
    try {
      const response = await fetch('https://api.xmpush.xiaomi.com/v3/message/regid', {
        method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
        headers: { authorization: 'key=' + config.APP_SECRET },
        body: new URLSearchParams({
          registration_id: device, restricted_package_name: config.PACKAGE, pass_through: '0',
          title: alert.title, description: alert.body, payload: JSON.stringify({ notificationId: id }),
          time_to_live: String(ttl * 1000), 'extra.channel_id': audible ? config.CHANNEL_ID : config.CHANNEL_ID + '_silent',
          'extra.template_id': config.TEMPLATE_ID, 'extra.template_param': '{}',
          'extra.notify_effect': '2',
          'extra.intent_uri': `intent:#Intent;action=${config.PACKAGE}.STAFF_NOTIFICATION;package=${config.PACKAGE};S.notificationId=${id};end`,
          'extra.jobkey': id, 'extra.notify_foreground': '0',
          notify_type: audible ? '1' : '0',
          notify_id: String(parseInt(id.replaceAll('-', '').slice(0, 7), 16)),
        }),
      });
      if (transient(response.status)) throw new Error('Mi Push temporarily unavailable');
      if (!response.ok) return 'failed';
      const result = await response.json() as { code?: number; result?: string; data?: { bad_regids?: unknown } };
      if (result.data?.bad_regids && String(result.data.bad_regids).split(',').includes(device)) return 'expired';
      if (result.code === 0 || result.result === 'ok') return 'accepted';
      if (result.code === 66007) return 'expired';
      if ([1, 10001, 10002, 10003, 10027, 20607, 65029, 200002].includes(result.code ?? -1)) {
        throw new Error('Mi Push temporarily unavailable');
      }
      return 'failed';
    } catch {
      throw new Error('Mi Push temporarily unavailable');
    }
  }
}

function transient(status: number) { return status === 408 || status === 429 || status >= 500; }

function credentials<K extends string>(prefix: string, fields: readonly K[]): Record<K, string> | null {
  const entries = fields.map(field => [field, process.env[`STAFF_${prefix}_${field}`]?.trim()] as const);
  if (entries.every(([, value]) => !value)) return null;
  if (entries.some(([, value]) => !value)) throw new Error(`Incomplete staff push configuration for ${prefix}`);
  return Object.fromEntries(entries) as Record<K, string>;
}

export function allowedWebEndpoint(endpoint: string): boolean {
  try {
    const url = new URL(endpoint);
    const hosts = ['fcm.googleapis.com', 'updates.push.services.mozilla.com', 'web.push.apple.com'];
    return url.protocol === 'https:' && !url.port && !url.username && !url.password && !url.hash &&
      (hosts.includes(url.hostname) || url.hostname.endsWith('.notify.windows.com'));
  } catch {
    return false;
  }
}
