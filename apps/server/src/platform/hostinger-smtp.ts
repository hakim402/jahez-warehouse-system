import { createTransport } from 'nodemailer';

export type HostingerSmtpConfig = { user: string; password: string };

export function createHostingerTransport(config: HostingerSmtpConfig) {
  return createTransport({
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
}
