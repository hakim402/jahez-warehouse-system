import { Injectable, ServiceUnavailableException } from '@nestjs/common';

@Injectable()
export class AccountEmailProvider {
  get available() {
    return Boolean(process.env.ACCOUNT_EMAIL_RESEND_KEY?.trim() && process.env.ACCOUNT_EMAIL_FROM?.trim());
  }

  async send(to: string, subject: string, message: string) {
    const apiKey = process.env.ACCOUNT_EMAIL_RESEND_KEY?.trim();
    const sender = process.env.ACCOUNT_EMAIL_FROM?.trim();
    if (!apiKey || !sender) throw new ServiceUnavailableException('Account email is unavailable');
    try {
      // Discard provider response bodies to keep addresses and delivery details out of logs.
      const response = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: { Authorization: 'Bearer ' + apiKey, 'Content-Type': 'application/json' },
        body: JSON.stringify({ from: sender, to: [to], subject, text: message }),
        redirect: 'error',
        signal: AbortSignal.timeout(8_000),
      });
      await response.body?.cancel();
      if (response.ok) return;
    } catch {
      // The account can request a new code after the cooldown.
    }
    throw new ServiceUnavailableException('Could not send account email. Try again later.');
  }
}
