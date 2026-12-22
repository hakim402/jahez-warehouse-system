import { domainToASCII } from 'node:url';

export function normalizeSignInEmail(value: unknown) {
  if (typeof value !== 'string' || value.length > 254) return null;
  const parts = value.trim().split('@');
  if (parts.length !== 2) return null;
  const [mailbox, suppliedDomain] = parts;
  if (!/^[\p{L}\p{M}\p{N}.-]+$/u.test(suppliedDomain)) return null;
  const domain = domainToASCII(suppliedDomain).toLowerCase();
  const atom = /^[a-z0-9!#$%&'*+\/=?^_`{|}~-]+$/i;
  const label = /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/;
  if (!mailbox || mailbox.length > 64 || !mailbox.split('.').every(part => atom.test(part)) ||
      !domain.includes('.') || !domain.split('.').every(part => label.test(part)) ||
      mailbox.length + domain.length + 1 > 254) return null;
  return mailbox.toLowerCase() + '@' + domain;
}
