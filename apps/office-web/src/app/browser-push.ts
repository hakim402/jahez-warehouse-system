const workerPath = '/staff-push.js';
const cacheName = 'jahez-office-push';
const bindingPath = '/.jahez-office-push-binding';
const authorityKey = 'jahez.office.push-session';
const preferenceKey = 'jahez.office.push-account';
export type PushBinding = { sessionId: string; account: string };

export function supportsPush() {
  return window.isSecureContext && 'serviceWorker' in navigator && 'PushManager' in window &&
    'Notification' in window && 'caches' in window;
}

export function claimPushSession(sessionId: string) {
  try { localStorage.setItem(authorityKey, sessionId); } catch { /* This browser cannot coordinate tabs. */ }
}

export function mayBindPush(sessionId: string) {
  try {
    const claimed = localStorage.getItem(authorityKey);
    return !claimed || claimed === sessionId;
  } catch { return true; }
}

export function pushPreference() {
  try { return localStorage.getItem(preferenceKey); } catch { return null; }
}

export function setPushPreference(account: string | null) {
  try {
    if (account) localStorage.setItem(preferenceKey, account);
    else localStorage.removeItem(preferenceKey);
  } catch {
    // This browser cannot remember the opt-in across sessions.
  }
}

export async function staffRegistration(create = false) {
  if (!supportsPush()) return undefined;
  if (create) {
    const registration = await navigator.serviceWorker.register(workerPath, { scope: '/' });
    return registration.active ? registration : navigator.serviceWorker.ready;
  }
  const registration = await navigator.serviceWorker.getRegistration('/');
  return registration?.active?.scriptURL === new URL(workerPath, location.origin).href ? registration : undefined;
}

export async function pushBinding(): Promise<PushBinding | null> {
  if (!supportsPush()) return null;
  const cached = await (await caches.open(cacheName)).match(bindingPath);
  return cached ? cached.json() : null;
}

export async function setPushBinding(binding: PushBinding | null) {
  const cache = await caches.open(cacheName);
  if (binding) await cache.put(bindingPath, new Response(JSON.stringify(binding)));
  else await cache.delete(bindingPath);
}

let work = Promise.resolve<unknown>(undefined);
export function withPushLock<T>(action: () => Promise<T>): Promise<T> {
  if (navigator.locks) return Promise.resolve(navigator.locks.request('jahez-office-push', action));
  const current = work.then(action, action);
  work = current;
  return current;
}

export async function clearBrowserPush(sessionId?: string) {
  if (!supportsPush()) return;
  await withPushLock(async () => {
    const binding = await pushBinding();
    if (sessionId && binding && binding.sessionId !== sessionId) return;
    await setPushBinding(null);
    const registration = await staffRegistration();
    if (!registration) return;
    const notifications = await registration.getNotifications();
    notifications.forEach(notification => notification.close());
    await (await registration.pushManager.getSubscription())?.unsubscribe();
  });
}
