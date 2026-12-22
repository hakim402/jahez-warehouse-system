import { Injectable, ServiceUnavailableException } from '@nestjs/common';
import { createTransport } from 'nodemailer';
import { normalizeSignInEmail } from './sign-in-email';

type AccountMailConfig =
  | { provider: 'hostinger'; user: string; password: string }
  | { provider: 'resend'; apiKey: string; sender: string };

export type AccountEmailMarkup = {
  html: string;
  inlineImages: { filename: string; content: Buffer; contentType: string; cid: string }[];
};

function accountMailConfig(): AccountMailConfig | undefined {
  const provider = process.env.ACCOUNT_EMAIL_PROVIDER?.trim() || 'resend';
  if (provider === 'hostinger') {
    const user = normalizeSignInEmail(process.env.ACCOUNT_EMAIL_SMTP_USER);
    const password = process.env.ACCOUNT_EMAIL_SMTP_PASSWORD;
    if (user && password?.trim()) return { provider, user, password };
  }
  if (provider === 'resend') {
    const apiKey = process.env.ACCOUNT_EMAIL_RESEND_KEY?.trim();
    const sender = process.env.ACCOUNT_EMAIL_FROM?.trim();
    if (apiKey && sender) return { provider, apiKey, sender };
  }
}

@Injectable()
export class AccountEmailProvider {
  get available() {
    return Boolean(accountMailConfig());
  }

  async send(to: string, subject: string, message: string, markup?: AccountEmailMarkup) {
    const config = accountMailConfig();
    if (!config) throw new ServiceUnavailableException('Account email is unavailable');
    try {
      if (config.provider === 'hostinger') {
        const smtp = createTransport({
          host: 'smtp.hostinger.com',
          port: 465,
          secure: true,
          tls: { minVersion: 'TLSv1.2', rejectUnauthorized: true },
          auth: { user: config.user, pass: config.password },
          connectionTimeout: 5_000,
          greetingTimeout: 5_000,
          socketTimeout: 8_000,
          disableFileAccess: true,
          disableUrlAccess: true,
        });
        const info = await smtp.sendMail({
          from: { name: 'Jahez', address: config.user }, to: { name: '', address: to }, subject, text: message,
          ...(markup && { html: markup.html, attachments: markup.inlineImages }),
        });
        if (info.accepted.length > 0) return;
        throw new Error('SMTP did not accept the recipient');
      }

      // Discard provider response bodies to keep addresses and delivery details out of logs.
      const response = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: { Authorization: 'Bearer ' + config.apiKey, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          from: config.sender, to: [to], subject, text: message,
          ...(markup && {
            html: markup.html,
            attachments: markup.inlineImages.map(image => ({
              filename: image.filename, content: image.content.toString('base64'),
              content_type: image.contentType, content_id: image.cid,
            })),
          }),
        }),
        redirect: 'error',
        signal: AbortSignal.timeout(8_000),
      });
      await response.body?.cancel();
      if (response.ok) return;
    } catch {
      // Provider errors can contain recipient addresses or SMTP authentication details.
    }
    throw new ServiceUnavailableException('Could not send account email. Try again later.');
  }
}
