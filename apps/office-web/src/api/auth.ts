import { installationId } from '../app/installation-id';
import { requestJson, type RequestOptions } from './client';

export type AuthSession = {
  accessToken: string;
  expiresIn: number;
  sessionId: string;
  user: {
    id: string;
    tenantId: string;
    role: 'owner' | 'trader' | 'worker';
    name: string;
  };
};

export type MfaChallenge = { status: 'mfa_required'; challengeToken: string; expiresIn: number };

export function isOfficeRole(role: AuthSession['user']['role'] | undefined) {
  return role === 'owner' || role === 'trader';
}

async function officeRequest<T>(path: string, json: RequestOptions['json']): Promise<T> {
  const request = () => requestJson<T>('/auth/office' + path, {
    method: 'POST', json, credentials: 'same-origin', officeSession: true,
  });
  // The refresh cookie is shared across tabs and rotates once per request.
  return navigator.locks ? navigator.locks.request('jahez-office-session', request) : request();
}

export function logIn(identifier: string, password: string) {
  const tenantId = import.meta.env.VITE_TENANT_ID?.trim() || undefined;
  const identity = identifier.includes('@') ? { email: identifier } : { phone: identifier };
  return officeRequest<AuthSession | MfaChallenge>('/login', { ...identity, password, tenantId, deviceId: installationId() });
}

export function completeMfaLogin(challengeToken: string, code: string) {
  return officeRequest<AuthSession>('/login/mfa', { challengeToken, code });
}

export function refreshAuth(sessionId: string) {
  return officeRequest<AuthSession>('/session/refresh', { sessionId });
}

export function logOutOffice(sessionId: string) {
  return officeRequest<void>('/session/logout', { sessionId });
}

export function logOut(token: string) {
  return requestJson<{ status: string }>('/auth/logout', { method: 'POST', token });
}

export function requestPasswordRecovery(email: string) {
  return requestJson<{ status: 'accepted' }>('/auth/password/recovery', {
    method: 'POST', json: { email, tenantId: import.meta.env.VITE_TENANT_ID?.trim() || undefined },
  });
}

export function resetOfficePassword(token: string, newPassword: string) {
  return requestJson<void>('/auth/password/reset', { method: 'POST', json: { token, newPassword } });
}
