import { useSyncExternalStore } from 'react';
import { completeMfaLogin, isOfficeRole, logIn, logOut, logOutOffice, refreshAuth, type AuthSession } from '../api/auth';
import { ApiError, requestBlob, requestJson, type RequestOptions } from '../api/client';
import { claimPushSession, clearBrowserPush, pushBinding } from './browser-push';
import { queryClient } from './query-client';

const storageKey = 'jahez.office.session';
const idleLimit = 30 * 60 * 1_000;
type OfficeSession = AuthSession & { expiresAt: number };
let lastActivity = Date.now();

function readSession(): OfficeSession | null {
  try {
    const stored = JSON.parse(sessionStorage.getItem(storageKey) ?? 'null') as {
      session?: OfficeSession;
      lastActivity?: number;
    } | null;
    const session = stored?.session;
    if (
      typeof session?.accessToken === 'string' &&
      typeof session.sessionId === 'string' && isOfficeRole(session.user?.role) &&
      typeof session.user.name === 'string' && typeof session.user.tenantId === 'string' &&
      typeof session.user.id === 'string' && Number.isFinite(session.expiresAt) &&
      typeof stored?.lastActivity === 'number' &&
      Date.now() - stored.lastActivity < idleLimit
    ) {
      lastActivity = stored.lastActivity;
      const { accessToken, expiresAt, expiresIn, sessionId, user } = session;
      const shortSession = { accessToken, expiresAt, expiresIn, sessionId, user };
      // Strip the older browser refresh credential without disturbing a still-valid access token.
      sessionStorage.setItem(storageKey, JSON.stringify({ session: shortSession, lastActivity }));
      return shortSession;
    }
    sessionStorage.removeItem(storageKey);
  } catch {
    // An unavailable or invalid browser store cannot restore a session.
  }
  return null;
}

const initialSession = readSession();
let snapshot = { session: initialSession, restoring: Boolean(initialSession) };
let pendingRefresh: { sessionId: string; request: Promise<AuthSession> } | undefined;
const listeners = new Set<() => void>();

function saveActivity() {
  try {
    if (snapshot.session) {
      sessionStorage.setItem(storageKey, JSON.stringify({
        session: snapshot.session,
        lastActivity,
      }));
    } else {
      sessionStorage.removeItem(storageKey);
    }
  } catch {
    // Sign-in still works within the page when browser storage is disabled.
  }
}

function publish(session: OfficeSession | null) {
  const previous = snapshot.session;
  if (previous?.sessionId !== session?.sessionId) {
    queryClient.clear();
    if (previous) void clearBrowserPush(previous.sessionId).catch(() => undefined);
  }
  snapshot = { session, restoring: false };
  saveActivity();
  listeners.forEach((listener) => listener());
}

function withExpiry(session: AuthSession): OfficeSession {
  return { ...session, expiresAt: Date.now() + session.expiresIn * 1_000 };
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

export function useSession() {
  return useSyncExternalStore(subscribe, () => snapshot);
}

export function currentSessionId() {
  return snapshot.session?.sessionId;
}

export class OfficeAccessError extends Error {}

export async function signIn(identifier: string, password: string) {
  const result = await logIn(identifier, password);
  if ('status' in result) return result;
  await publishSignIn(result);
}

export async function signInWithMfa(challengeToken: string, code: string) {
  await publishSignIn(await completeMfaLogin(challengeToken, code));
}

async function publishSignIn(session: AuthSession) {
  if (!isOfficeRole(session.user.role)) {
    void logOut(session.accessToken).catch(() => undefined);
    throw new OfficeAccessError();
  }
  lastActivity = Date.now();
  claimPushSession(session.sessionId);
  const binding = await pushBinding().catch(() => null);
  if (binding && binding.sessionId !== session.sessionId) {
    await clearBrowserPush(binding.sessionId).catch(() => undefined);
  }
  publish(withExpiry(session));
}

async function refresh(session: OfficeSession) {
  if (snapshot.session !== session) {
    return snapshot.session?.sessionId === session.sessionId ? snapshot.session : null;
  }

  // A refresh token can only be used once even when several requests get a 401.
  const activeRefresh = pendingRefresh?.sessionId === session.sessionId
    ? pendingRefresh
    : { sessionId: session.sessionId, request: refreshAuth(session.sessionId) };
  pendingRefresh = activeRefresh;
  try {
    const renewed = await activeRefresh.request;
    if (snapshot.session === session) {
      const officeRole = isOfficeRole(renewed.user.role);
      publish(officeRole ? withExpiry(renewed) : null);
      if (!officeRole) void logOut(renewed.accessToken).catch(() => undefined);
    }
  } catch (error) {
    if (snapshot.session === session) {
      const rejected = error instanceof ApiError && [400, 401, 403].includes(error.status);
      // A transient refresh failure does not invalidate an access token that is still valid.
      publish(!rejected && Date.now() < session.expiresAt ? session : null);
    }
  } finally {
    if (pendingRefresh === activeRefresh) pendingRefresh = undefined;
  }
  return snapshot.session?.sessionId === session.sessionId ? snapshot.session : null;
}

export function refreshCurrentSession() {
  const session = snapshot.session;
  return session ? refresh(session) : Promise.resolve(null);
}

export function restoreSession() {
  if (!initialSession) return Promise.resolve(null);
  if (initialSession.expiresAt - Date.now() > 5_000) {
    publish(initialSession);
    return Promise.resolve(initialSession);
  }
  return refresh(initialSession);
}

export async function signOut() {
  const session = snapshot.session;
  const activeRefresh = pendingRefresh?.sessionId === session?.sessionId ? pendingRefresh : undefined;
  publish(null);
  if (!session) return;

  try {
    let token = session.accessToken;
    if (activeRefresh) token = (await activeRefresh.request).accessToken;
    if (Date.now() < session.expiresAt || activeRefresh) try {
      await requestJson('/staff/push/web', { method: 'DELETE', token, signal: AbortSignal.timeout(2_000) });
    } catch {
      // Logout revokes server delivery even if subscription cleanup fails.
    }
    await logOutOffice(session.sessionId).catch(() => logOut(token));
  } catch {
    try { await logOutOffice(session.sessionId); }
    catch { /* Local credentials are cleared if the server cannot be reached. */ }
  }
}

export function watchIdleSession() {
  let lastSaved = lastActivity;
  const checkIdle = () => {
    if (Date.now() - lastActivity >= idleLimit) void signOut();
  };
  const recordActivity = () => {
    checkIdle();
    if (!snapshot.session) return;
    lastActivity = Date.now();
    if (lastActivity - lastSaved >= 15_000) {
      saveActivity();
      lastSaved = lastActivity;
    }
  };

  window.addEventListener('pointerdown', recordActivity);
  window.addEventListener('keydown', recordActivity);
  window.addEventListener('scroll', recordActivity, true);
  document.addEventListener('visibilitychange', checkIdle);
  const timer = window.setInterval(checkIdle, 15_000);
  return () => {
    window.removeEventListener('pointerdown', recordActivity);
    window.removeEventListener('keydown', recordActivity);
    window.removeEventListener('scroll', recordActivity, true);
    document.removeEventListener('visibilitychange', checkIdle);
    window.clearInterval(timer);
  };
}

type AuthenticatedOptions = Omit<RequestOptions, 'token'>;

async function authenticatedRequest<T>(
  path: string,
  options: AuthenticatedOptions,
  send: (path: string, options: RequestOptions) => Promise<T>,
): Promise<T> {
  const current = snapshot.session;
  if (!current) throw new ApiError(401);

  const needsRefresh = current.expiresAt - Date.now() <= 5_000;
  const session = needsRefresh ? await refresh(current) : current;
  options.signal?.throwIfAborted();
  if (!session) throw new ApiError(401);

  try {
    return await send(path, { ...options, token: session.accessToken });
  } catch (error) {
    if (!(error instanceof ApiError) || error.status !== 401 || options.signal?.aborted) throw error;
    if (needsRefresh) {
      if (snapshot.session === session) publish(null);
      throw error;
    }
    const renewed = await refresh(session);
    options.signal?.throwIfAborted();
    if (!renewed) throw error;
    try {
      return await send(path, { ...options, token: renewed.accessToken });
    } catch (retryError) {
      if (retryError instanceof ApiError && retryError.status === 401 && snapshot.session === renewed) {
        publish(null);
      }
      throw retryError;
    }
  }
}

export function authenticatedJson<T>(path: string, options: AuthenticatedOptions = {}): Promise<T> {
  return authenticatedRequest(path, options, requestJson<T>);
}

export function authenticatedForm<T>(path: string, form: FormData, options: AuthenticatedOptions = {}): Promise<T> {
  return authenticatedRequest(path, { ...options, form }, requestJson<T>);
}

export function authenticatedBlob(path: string, options: AuthenticatedOptions = {}): Promise<Blob> {
  return authenticatedRequest(path, options, requestBlob);
}
