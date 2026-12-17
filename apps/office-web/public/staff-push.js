const cacheName = 'jahez-office-push';
const bindingPath = '/.jahez-office-push-binding';

self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));

self.addEventListener('push', event => {
  let id;
  try { id = event.data?.json().notificationId; } catch { return; }
  if (typeof id !== 'string' || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(id)) return;
  const show = async () => {
    if (!await (await caches.open(cacheName)).match(bindingPath)) return;
    await self.registration.showNotification('Jahez', {
      body: 'You have a warehouse update.', tag: 'jahez-staff-' + id, data: { notificationId: id },
    });
  };
  event.waitUntil(navigator.locks ? navigator.locks.request('jahez-office-push', show) : show());
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const id = event.notification.data?.notificationId;
  const path = '/inbox' + (id ? '?notification=' + encodeURIComponent(id) : '');
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const office = windows.find(client => client.focused) ?? windows[0];
    if (office && await office.navigate(path)) { await office.focus(); return; }
    await self.clients.openWindow(path);
  })());
});

self.addEventListener('pushsubscriptionchange', event => {
  event.waitUntil((async () => {
    await (await caches.open(cacheName)).delete(bindingPath);
    for (const client of await self.clients.matchAll({ type: 'window' })) {
      client.postMessage({ type: 'staff.push.changed' });
    }
  })());
});
