import { createContext, useEffect, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { ApiError } from '../../api/client';
import {
  claimPushSession, clearBrowserPush, mayBindPush, pushBinding, pushPreference, setPushBinding, setPushPreference, staffRegistration, supportsPush, withPushLock,
} from '../../app/browser-push';
import { installationId } from '../../app/installation-id';
import { authenticatedJson, currentSessionId, useSession } from '../../app/session';

type AlertStatus = 'unsupported' | 'unavailable' | 'blocked' | 'off' | 'on' | 'checking' | 'working' | 'sign_in' | 'error' | 'preferences_off';
type Availability = { web: boolean; vapidPublicKey?: string };

function stillSignedIn(sessionId: string) {
  if (currentSessionId() !== sessionId || !mayBindPush(sessionId)) throw new DOMException('The session changed', 'AbortError');
}

function decodeKey(value: string) {
  return Uint8Array.from(atob(value.replace(/-/g, '+').replace(/_/g, '/')), char => char.charCodeAt(0));
}

async function bindSubscription(sessionId: string, account: string, vapidKey: string, interactive: boolean) {
  await withPushLock(async () => {
    stillSignedIn(sessionId);
    if (!interactive && pushPreference() !== account) throw new DOMException('Browser preference changed', 'AbortError');
    const registration = await staffRegistration(true);
    if (!registration) throw new Error('Push registration unavailable');
    const previous = await pushBinding();
    let subscription = await registration.pushManager.getSubscription();
    const key = decodeKey(vapidKey);
    const existingKey = subscription?.options.applicationServerKey;
    const sameKey = existingKey && new Uint8Array(existingKey).every((value, index, bytes) =>
      bytes.length === key.length && value === key[index]);
    const expiry = subscription?.expirationTime;
    if (subscription && (!sameKey || expiry != null && expiry <= Date.now() || previous && previous.account !== account)) {
      await setPushBinding(null);
      await subscription.unsubscribe();
      subscription = null;
    }
    if (previous?.sessionId !== sessionId) {
      await setPushBinding(null);
      for (const notification of await registration.getNotifications()) notification.close();
    }
    stillSignedIn(sessionId);
    subscription ??= await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key });
    const { endpoint, keys } = subscription.toJSON();
    if (!endpoint || !keys?.p256dh || !keys.auth) throw new Error('Push subscription incomplete');
    stillSignedIn(sessionId);
    await authenticatedJson('/staff/push', { method: 'PUT', json: {
      provider: 'web', installationId: installationId(), target: { endpoint, keys: { p256dh: keys.p256dh, auth: keys.auth } },
      ...(subscription.expirationTime == null ? {} : { expiresAt: new Date(subscription.expirationTime).toISOString() }),
    } });
    stillSignedIn(sessionId);
    await setPushBinding({ account, sessionId });
    setPushPreference(account);
  });
}

export function useBrowserAlerts(allowed: boolean | undefined) {
  const { session } = useSession();
  const id = session?.sessionId;
  const account = session ? session.user.tenantId + '/' + session.user.id : '';
  const supported = supportsPush();
  const availability = useQuery({
    queryKey: ['staff-push', id], enabled: Boolean(id) && supported,
    queryFn: ({ signal }) => authenticatedJson<Availability>('/staff/push', { signal }),
    refetchOnWindowFocus: 'always',
  });
  const key = availability.data?.vapidPublicKey;
  const available = allowed && availability.data?.web && key;
  const [state, setState] = useState<AlertStatus>('off');

  useEffect(() => {
    if (allowed === undefined || !id || !supported || !availability.data) return;
    let disposed = false;
    const synchronize = async () => {
      try {
        const binding = await pushBinding();
        if (disposed) return;
        if (!mayBindPush(id)) { setState('off'); return; }
        if (Notification.permission !== 'granted' || !available || pushPreference() !== account) {
          if (binding?.sessionId === id || binding && binding.account !== account) {
            await clearBrowserPush(binding.sessionId);
            if (binding.sessionId === id) await authenticatedJson('/staff/push/web', { method: 'DELETE' }).catch(() => undefined);
          }
          if (!disposed) setState(Notification.permission === 'denied' ? 'blocked' : 'off');
          return;
        }
        await bindSubscription(id, account, key!, false);
        if (!disposed) setState('on');
      } catch (error) {
        if (!disposed) setState(error instanceof ApiError && error.status === 409 ? 'sign_in' : 'error');
      }
    };
    const foreground = () => { if (document.visibilityState === 'visible') void synchronize(); };
    const storageChanged = (event: StorageEvent) => { if (event.key === 'jahez.office.push-session') void synchronize(); };
    const changed = (event: MessageEvent) => { if (event.data?.type === 'staff.push.changed') void synchronize(); };
    if (availability.data) void synchronize();
    document.addEventListener('visibilitychange', foreground);
    window.addEventListener('storage', storageChanged);
    navigator.serviceWorker.addEventListener('message', changed);
    const interval = window.setInterval(foreground, 60_000);
    return () => {
      disposed = true;
      document.removeEventListener('visibilitychange', foreground);
      window.removeEventListener('storage', storageChanged);
      navigator.serviceWorker.removeEventListener('message', changed);
      window.clearInterval(interval);
    };
  }, [id, account, supported, allowed, available, key, availability.data]);

  async function enable() {
    if (!id || !available || !key) return;
    setState('working');
    try {
      const permission = await Notification.requestPermission();
      if (permission !== 'granted') { setState(permission === 'denied' ? 'blocked' : 'off'); return; }
      claimPushSession(id);
      await bindSubscription(id, account, key, true);
      setState('on');
    } catch (error) {
      setState(error instanceof ApiError && error.status === 409 ? 'sign_in' : 'error');
    }
  }

  async function disable() {
    if (!id) return;
    setState('working');
    if (pushPreference() === account) setPushPreference(null);
    try {
      await clearBrowserPush(id);
      stillSignedIn(id);
      await authenticatedJson('/staff/push/web', { method: 'DELETE' });
      setState('off');
    } catch { setState('error'); }
  }

  const status: AlertStatus = allowed === false ? 'preferences_off' : !supported ? 'unsupported' : allowed === undefined || availability.isPending ? 'checking' :
    !available ? 'unavailable' : Notification.permission === 'denied' ? 'blocked' : state;
  return { status, enable, disable };
}

export const BrowserAlertsContext = createContext<ReturnType<typeof useBrowserAlerts> | null>(null);
