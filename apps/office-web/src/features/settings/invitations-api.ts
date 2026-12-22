import { useInfiniteQuery } from '@tanstack/react-query';
import { ApiError } from '../../api/client';
import { authenticatedJson, useSession } from '../../app/session';
import type { ManagedRole } from './settings-api';

export type Invitation = {
  id: string; email: string; phone: string | null; role: ManagedRole; warehouseIds: string[];
  createdAt: string; expiresAt: string; acceptedAt: string | null;
  delivery: 'pending' | 'sent' | 'failed';
  status: 'pending' | 'accepted' | 'expired' | 'revoked';
};

type Page = { items: Invitation[]; nextCursor: string | null; emailAvailable: boolean };
const path = '/settings/invitations';
export const invitationKey = (sessionId: string | undefined) => ['staff-invitations', sessionId] as const;

export function useInvitations() {
  const { session } = useSession();
  return useInfiniteQuery({
    queryKey: invitationKey(session?.sessionId),
    enabled: session?.user.role === 'owner',
    initialPageParam: '',
    queryFn: ({ pageParam, signal }) =>
      authenticatedJson<Page>(path + (pageParam ? '?cursor=' + encodeURIComponent(pageParam) : ''), { signal }),
    getNextPageParam: last => last.nextCursor ?? undefined,
    refetchInterval: 30_000,
  });
}

export function inviteStaff(body: { email: string; phone?: string | null; role: ManagedRole; warehouseIds: string[]; clientOperationId: string }) {
  return authenticatedJson<Invitation>(path, { method: 'POST', json: body });
}

export function changeInvitation(id: string, action: 'resend' | 'revoke') {
  return authenticatedJson<Invitation>(path + '/' + encodeURIComponent(id) + '/' + action, { method: 'POST' });
}

export function invitationError(error: unknown) {
  if (!(error instanceof ApiError)) return 'invitationFailed';
  if (error.status === 429) return 'invitationResendWait';
  if (error.status === 503) return 'invitationEmailUnavailable';
  if (error.status === 403) return 'restricted';
  switch (error.details.code) {
    case 'INVITATION_INVALID': return 'invitationLinkInvalid';
    case 'INVITATION_PENDING': return 'invitationAlreadyPending';
    case 'INVITATION_ACCOUNT_CONFLICT': return 'invitationAccountConflict';
    case 'INVALID_WAREHOUSE': return 'warehouseConflict';
    case 'INVALID_INVITATION_PHONE': return 'invitationPhoneHint';
    case 'INVALID_EMAIL': return 'invitationEmailInvalid';
    case 'PASSWORD_LENGTH': return 'passwordLengthHint';
    default: return 'invitationFailed';
  }
}
