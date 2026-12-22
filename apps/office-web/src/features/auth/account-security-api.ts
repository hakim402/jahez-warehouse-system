import { useInfiniteQuery, useQuery } from '@tanstack/react-query';
import { authenticatedJson, useSession } from '../../app/session';

type Browser = 'chrome' | 'edge' | 'firefox' | 'safari' | 'opera' | 'samsung';
type Platform = 'windows' | 'macos' | 'linux' | 'chromeos' | 'iphone' | 'ipad' | 'android';
export type SessionDevice = { browser: Browser | null; platform: Platform | null };

export type OfficeSession = {
  id: string;
  device: SessionDevice | null;
  createdAt: string;
  lastUsedAt: string | null;
};

export type AccountAction =
  | 'user.created' | 'user.updated' | 'profile.name_updated' | 'profile.photo_updated'
  | 'profile.photo_removed' | 'profile.email_verified' | 'user.password_changed'
  | 'user.password_recovered' | 'user.password_reset' | 'auth.other_sessions_revoked'
  | 'auth.mfa_enabled' | 'auth.mfa_replaced' | 'auth.mfa_recovery_used'
  | 'auth.sign_in' | 'auth.sign_out' | 'auth.session_revoked';

type ActivityPage = {
  items: { id: string; kind: AccountAction; occurredAt: string; device: SessionDevice | null }[];
  nextCursor: string | null;
};

export const officeSessionsKey = (sessionId: string | undefined) => ['sessions', sessionId] as const;
export const accountActivityKey = (sessionId: string | undefined) => ['account-activity', sessionId] as const;

export function useOfficeSessions() {
  const { session } = useSession();
  return useQuery({
    queryKey: officeSessionsKey(session?.sessionId),
    enabled: Boolean(session),
    refetchInterval: 30_000,
    queryFn: ({ signal }) => authenticatedJson<OfficeSession[]>('/auth/sessions', { signal }),
  });
}

export function useAccountActivity() {
  const { session } = useSession();
  return useInfiniteQuery({
    queryKey: accountActivityKey(session?.sessionId),
    enabled: Boolean(session),
    initialPageParam: '',
    queryFn: ({ pageParam, signal }) => authenticatedJson<ActivityPage>(
      '/auth/activity' + (pageParam ? '?cursor=' + encodeURIComponent(pageParam) : ''), { signal }),
    getNextPageParam: (last) => last.nextCursor ?? undefined,
  });
}

export function revokeOfficeSession(id: string) {
  return authenticatedJson('/auth/sessions/' + encodeURIComponent(id), { method: 'DELETE' });
}

export function revokeOtherOfficeSessions() {
  return authenticatedJson<{ revokedCount: number }>('/auth/sessions/revoke-others', { method: 'POST' });
}
