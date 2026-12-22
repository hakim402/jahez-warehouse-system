import { useQuery } from '@tanstack/react-query';
import { ApiError } from '../../api/client';
import { authenticatedJson, useSession } from '../../app/session';

export type MfaStatus = { enabled: boolean; available: boolean; recoveryCodesRemaining: number };
export type MfaSetup = { secret: string; qrCode: string; expiresIn: number };
const path = '/auth/mfa';
export const mfaKey = (sessionId: string | undefined) => ['owner-mfa', sessionId] as const;

export function useMfaStatus() {
  const { session } = useSession();
  return useQuery({
    queryKey: mfaKey(session?.sessionId),
    enabled: session?.user.role === 'owner',
    queryFn: ({ signal }) => authenticatedJson<MfaStatus>(path, { signal }),
  });
}

export function beginMfaSetup(currentPassword: FormDataEntryValue | null) {
  return authenticatedJson<MfaSetup>(path + '/setup', { method: 'POST', json: { currentPassword } });
}

export function confirmMfaSetup(code: FormDataEntryValue | null) {
  return authenticatedJson<{ recoveryCodes: string[] }>(path + '/confirm', { method: 'POST', json: { code } });
}

export function mfaError(error: unknown) {
  if (!(error instanceof ApiError)) return 'mfaFailed';
  switch (error.details.code) {
    case 'CURRENT_PASSWORD_INVALID': return 'currentPasswordInvalid';
    case 'MFA_CHALLENGE_INVALID': return 'mfaChallengeExpired';
    case 'MFA_SETUP_EXPIRED': return 'mfaSetupExpired';
    case 'MFA_REAUTH_REQUIRED': return 'mfaSignInAgain';
    case 'MFA_CODE_INVALID': return 'mfaCodeInvalid';
    case 'MFA_RATE_LIMITED': return 'mfaRateLimited';
    case 'MFA_UNAVAILABLE': return 'mfaUnavailable';
    default: return 'mfaFailed';
  }
}
