import { installationId } from '../app/installation-id';
import { requestJson } from './client';

export type AuthSession = {
  accessToken: string;
  refreshToken: string;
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

export function logIn(identifier: string, password: string) {
  const tenantId = import.meta.env.VITE_TENANT_ID?.trim() || undefined;
  const identity = identifier.includes('@') ? { email: identifier } : { phone: identifier };
  return requestJson<AuthSession | MfaChallenge>('/auth/login', {
    method: 'POST',
    json: { ...identity, password, tenantId, deviceId: installationId() },
  });
}

export function completeMfaLogin(challengeToken: string, code: string) {
  return requestJson<AuthSession>('/auth/login/mfa', { method: 'POST', json: { challengeToken, code } });
}

export function refreshAuth(refreshToken: string) {
  return requestJson<AuthSession>('/auth/refresh', {
    method: 'POST',
    json: { refreshToken },
  });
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
