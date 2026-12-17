export const installationUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

const key = 'jahez.office.installation';
let memoryId: string | undefined;

function newInstallationId() {
  if (crypto.randomUUID) return crypto.randomUUID();
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  const hex = Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('');
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-');
}

export function installationId() {
  try {
    const saved = localStorage.getItem(key);
    if (saved && installationUuid.test(saved)) return saved;
    const created = memoryId ??= newInstallationId();
    localStorage.setItem(key, created);
    return created;
  } catch {
    return memoryId ??= newInstallationId();
  }
}
