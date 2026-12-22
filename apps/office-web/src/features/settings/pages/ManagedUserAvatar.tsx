import { ProfileAvatar } from '../../auth/ProfileAvatar';
import { useBlobUrl } from '../../files/use-blob-url';
import { useManagedUserPhoto, type ManagedUser } from '../settings-api';

export function ManagedUserAvatar({ user }: { user: ManagedUser }) {
  const photo = useManagedUserPhoto(user);
  const photoUrl = useBlobUrl(user.hasPhoto && photo.isSuccess ? photo.data : undefined);
  return <ProfileAvatar name={user.name} photoUrl={photoUrl} />;
}
