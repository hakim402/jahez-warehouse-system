import { ServiceUnavailableException } from '@nestjs/common';
import { createCipheriv, createDecipheriv, createHash, randomBytes } from 'node:crypto';
import { verify } from 'otplib';

export function ownerMfaKey() {
  const value = process.env.OWNER_MFA_ENCRYPTION_KEY?.trim();
  return value && /^[a-f0-9]{64}$/i.test(value) ? Buffer.from(value, 'hex') : null;
}

export function mfaUnavailable() {
  return new ServiceUnavailableException({ code: 'MFA_UNAVAILABLE', message: 'Authenticator verification is unavailable' });
}

export function sealAuthenticatorSecret(secret: string, key: Buffer, scope: string) {
  const nonce = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, nonce);
  cipher.setAAD(Buffer.from(scope));
  const ciphertext = Buffer.concat([cipher.update(secret, 'utf8'), cipher.final()]);
  return Buffer.concat([nonce, cipher.getAuthTag(), ciphertext]).toString('base64');
}

async function verifyAuthenticator(secret: string, code: string, afterTimeStep?: number) {
  if (!/^[0-9]{6}$/.test(code)) return null;
  const result = await verify({ strategy: 'totp', secret, token: code, epochTolerance: 30, afterTimeStep });
  return result.valid && 'timeStep' in result ? result.timeStep : null;
}

export function verifyAuthenticatorSecret(box: string, scope: string, code: string, afterTimeStep?: number) {
  const key = ownerMfaKey();
  if (!key) throw mfaUnavailable();
  let secret: string;
  try {
    const packed = Buffer.from(box, 'base64');
    const decipher = createDecipheriv('aes-256-gcm', key, packed.subarray(0, 12));
    decipher.setAAD(Buffer.from(scope));
    decipher.setAuthTag(packed.subarray(12, 28));
    secret = Buffer.concat([decipher.update(packed.subarray(28)), decipher.final()]).toString('utf8');
  } catch {
    throw mfaUnavailable();
  }
  return verifyAuthenticator(secret, code, afterTimeStep);
}

export function mfaDigest(value: string) {
  return createHash('sha256').update(value).digest('hex');
}

export function recoveryCodes() {
  return Array.from({ length: 8 }, () => randomBytes(16).toString('hex').match(/.{8}/g)!.join('-'));
}

export function recoveryDigest(code: string) {
  return /^(?:[0-9a-f]{32}|[0-9a-f]{8}(?:-[0-9a-f]{8}){3})$/i.test(code)
    ? mfaDigest(code.replaceAll('-', '').toLowerCase()) : null;
}
