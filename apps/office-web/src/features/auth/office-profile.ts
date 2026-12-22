import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { authenticatedBlob, authenticatedForm, authenticatedJson, currentSessionId, useSession } from '../../app/session';
import { useBlobUrl } from '../files/use-blob-url';
import { accountActivityKey } from './account-security-api';
import { optimizePhoto } from '../../shared/files/optimize-photo';

const profilePath = '/auth/profile';

export type OfficeProfile = {
  name: string;
  phone: string;
  role: 'owner' | 'trader';
  hasPhoto: boolean;
  signInEmail: string | null;
  suggestedSignInEmail?: string;
  pendingEmail: string | null;
  emailAvailable: boolean;
};

type Change = { name: string } | { photo: File | null } |
  { email: string; currentPassword: string } | { code: string };

export function useOfficeProfile() {
  const { session } = useSession();
  const sessionId = session?.sessionId;
  const query = useQuery({
    queryKey: ['office-profile', sessionId],
    queryFn: ({ signal }) => authenticatedJson<OfficeProfile>(profilePath, { signal }),
    enabled: Boolean(sessionId),
    staleTime: 60_000,
  });
  const photo = useQuery({
    queryKey: ['office-profile-photo', sessionId],
    queryFn: ({ signal }) => authenticatedBlob(profilePath + '/photo', { signal }),
    enabled: Boolean(sessionId && query.data?.hasPhoto),
    staleTime: 60_000,
  });
  const photoUrl = useBlobUrl(query.data?.hasPhoto ? photo.data : undefined);
  return { query, photoUrl };
}

export function useUpdateOfficeProfile() {
  const { session } = useSession();
  const sessionId = session?.sessionId;
  const cache = useQueryClient();
  return useMutation({
    mutationFn: async (change: Change) => {
      if ('email' in change) {
        await authenticatedJson(profilePath + '/email/request', { method: 'POST', json: change });
      } else if ('code' in change) {
        await authenticatedJson(profilePath + '/email/confirm', { method: 'POST', json: change });
      } else if ('name' in change) {
        await authenticatedJson(profilePath, { method: 'PATCH', json: change });
      } else if (change.photo) {
        const photo = await optimizePhoto(change.photo, 512);
        if (!sessionId || currentSessionId() !== sessionId) return;
        const form = new FormData();
        form.set('photo', photo);
        await authenticatedForm(profilePath + '/photo', form, { method: 'PUT' });
      } else {
        await authenticatedJson(profilePath + '/photo', { method: 'DELETE' });
      }
    },
    onSuccess: async (_, change) => {
      if (currentSessionId() !== sessionId) return;
      await Promise.all([
        cache.invalidateQueries({ queryKey: ['office-profile', sessionId] }),
        'email' in change ? undefined : cache.invalidateQueries({ queryKey: accountActivityKey(sessionId) }),
      ]);
      if ('photo' in change) {
        if (change.photo) await cache.invalidateQueries({ queryKey: ['office-profile-photo', sessionId] });
        else cache.removeQueries({ queryKey: ['office-profile-photo', sessionId] });
      }
    },
  });
}
