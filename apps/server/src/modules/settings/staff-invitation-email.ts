import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { AccountEmailMarkup } from '../auth/account-email.provider';
import type { UserRole } from '../tenancy/types';

const mark = join(__dirname, '../../assets/staff-invitations/jahez-mark.png');
const markId = 'invitation-mark@jahez.online';
const timeZone = 'Asia/Shanghai';
const date = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'long', year: 'numeric', timeZone });
const time = new Intl.DateTimeFormat('en-US', { hour: 'numeric', minute: '2-digit', timeZone });
const roleNames = { owner: 'Owner', trader: 'Trader', worker: 'Warehouse worker' };

const entities: Record<string, string> = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
function escapeHtml(value: string) {
  return value.replace(/[&<>"']/g, char => entities[char]);
}

interface InvitationEmail {
  company: string;
  role: UserRole;
  phone: string | null;
  expiresAt: Date;
  link: URL;
}

export async function renderStaffInvitationEmail(invite: InvitationEmail) {
  const worker = invite.role === 'worker';
  const company = invite.company.replace(/\s+/g, ' ').trim() || 'Your company';
  const product = worker ? 'Worker Mobile' : 'Office';
  const app = 'Jahez ' + product;
  const role = roleNames[invite.role];
  const subject = `Your ${app} invitation`;
  const headline = worker ? 'You’re invited to join the warehouse team' : 'You’re invited to join Jahez Office';
  const intro = worker ? `${company} has invited you to use Jahez Worker Mobile.` : `${company} has invited you to its workspace.`;
  const introText = `${intro} Accept the invitation to set your password and get started.`;
  const expiry = `Expires ${date.format(invite.expiresAt)} at ${time.format(invite.expiresAt)} China time`;
  const signIn = `${worker ? `After accepting, open ${app} and sign in` : `After accepting, sign in to ${app}`} with this email address` +
    `${invite.phone ? ` or ${invite.phone}` : ''} and the password you create.`;
  const note = 'If you weren’t expecting this invitation, you can ignore this email.';
  const link = invite.link.href;
  const text = [headline, introText, `Company: ${company}\nYour role: ${role}`,
    `Accept invitation: ${link}`, expiry, signIn, note].join('\n\n');

  const html = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="light dark">
  <meta name="supported-color-schemes" content="light dark">
  <title>${subject}</title>
  <style>
    :root { color-scheme: light dark; }
    @media screen and (max-width: 480px) {
      .jahez-outer { padding: 10px !important; }
      .jahez-pad { padding-left: 16px !important; padding-right: 16px !important; }
      .jahez-cta-table { width: 100% !important; }
    }
    @media (prefers-color-scheme: dark) {
      .jahez-bg { background-color: #171225 !important; }
      .jahez-paper { background-color: #20192f !important; border-color: #493b5e !important; }
      .jahez-tint { background-color: #322544 !important; }
      .jahez-ink { color: #f5f1ff !important; }
      .jahez-muted { color: #c4b9d8 !important; }
      .jahez-divider { border-color: #493b5e !important; }
      .jahez-cta { background-color: #ad93ff !important; color: #19102d !important; }
    }
  </style>
</head>
<body class="jahez-bg" style="margin:0;padding:0;background-color:#f7f8fa;">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
    <tr><td class="jahez-outer" align="center" style="padding:24px 12px;">
      <!--[if mso]><table role="presentation" width="560" cellpadding="0" cellspacing="0" border="0"><tr><td><![endif]-->
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" class="jahez-paper jahez-ink"
        style="width:100%;max-width:560px;border:1px solid #e4ddf3;border-radius:14px;background-color:#fff;color:#17132b;font-family:Arial,sans-serif;">
        <tr><td class="jahez-pad jahez-divider" style="padding:13px 27px;border-bottom:1px solid #e4ddf3;border-top:3px solid #5734c9;">
          <table role="presentation" cellpadding="0" cellspacing="0" border="0">
            <tr>
              <td width="39" height="39" align="center" class="jahez-tint" style="background-color:#f4f1ff;border-radius:9px;">
                <img src="cid:${markId}" width="29" height="20" alt="" style="display:block;border:0;">
              </td>
              <td class="jahez-ink" style="padding-left:10px;font:700 17px Arial,sans-serif;color:#17132b;">Jahez</td>
              <td class="jahez-muted" style="padding-left:10px;font:600 13px Arial,sans-serif;color:#625b78;">${product}</td>
            </tr>
          </table>
        </td></tr>
        <tr><td class="jahez-pad" style="padding:26px 27px;">
          <h1 class="jahez-ink" style="margin:0;color:#17132b;font-size:27px;line-height:1.2;font-weight:700;">${headline}</h1>
          <p class="jahez-muted" style="margin:10px 0 17px;color:#5e5771;font-size:14px;line-height:1.55;">${escapeHtml(introText)}</p>
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" class="jahez-tint"
            style="table-layout:fixed;background-color:#f4f1ff;border-radius:8px;">
            <tr>
              <td width="50%" valign="top" style="padding:10px 12px;overflow-wrap:anywhere;word-break:break-word;">
                <span class="jahez-muted" style="color:#625b78;font-size:12px;">Company</span><br>
                <strong class="jahez-ink" style="color:#17132b;font-size:14px;"><bdi>${escapeHtml(company)}</bdi></strong>
              </td>
              <td width="50%" valign="top" style="padding:10px 12px;">
                <span class="jahez-muted" style="color:#625b78;font-size:12px;">Your role</span><br>
                <strong class="jahez-ink" style="color:#17132b;font-size:14px;">${role}</strong>
              </td>
            </tr>
          </table>
          <table role="presentation" cellpadding="0" cellspacing="0" border="0" class="jahez-cta-table" style="margin-top:18px;">
            <tr><td class="jahez-cta" align="center" style="background-color:#5734c9;color:#fff;border-radius:8px;mso-padding-alt:13px 18px;">
              <a href="${escapeHtml(link)}" class="jahez-cta" style="display:block;padding:13px 18px;color:#fff;background-color:#5734c9;
                border-radius:8px;font-size:14px;line-height:18px;font-weight:700;text-decoration:none;mso-padding-alt:0;">Accept invitation</a>
            </td></tr>
          </table>
          <p class="jahez-muted" style="margin:9px 0 17px;color:#625b78;font-size:12px;line-height:1.5;">${expiry}</p>
          <p class="jahez-ink" style="margin:0;color:#17132b;font-size:13px;line-height:1.5;">${escapeHtml(signIn)}</p>
        </td></tr>
        <tr><td class="jahez-pad jahez-bg jahez-divider jahez-muted" style="padding:13px 27px;border-top:1px solid #e4ddf3;
          border-radius:0 0 14px 14px;background-color:#f7f8fa;color:#625b78;font-size:12px;line-height:1.5;">${note}</td></tr>
      </table>
      <!--[if mso]></td></tr></table><![endif]-->
    </td></tr>
  </table>
</body>
</html>`;
  const markup: AccountEmailMarkup = {
    html,
    inlineImages: [{ filename: 'jahez-mark.png', content: await readFile(mark), contentType: 'image/png', cid: markId }],
  };
  return { subject, text, markup };
}
