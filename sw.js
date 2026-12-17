/* MESINBOOK service worker — cache app shell (stale-while-revalidate).
   Panggilan ke Supabase (data) SELALU ke jaringan, tidak pernah dari cache. */
const CACHE = 'mesinbook-v1';
const ASSETS = ['./', './index.html', './supabase-config.js', './logo-kecil.webp', './logo.png', './manifest.json'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(ASSETS)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.hostname.endsWith('supabase.co')) return;
  e.respondWith(
    caches.match(e.request).then(cached => {
      const network = fetch(e.request).then(resp => {
        if (resp && resp.ok && url.origin === location.origin) {
          const copy = resp.clone();
          caches.open(CACHE).then(c => c.put(e.request, copy));
        }
        return resp;
      }).catch(() => cached);
      return cached || network;
    })
  );
});

self.addEventListener('push', e => {
  let data = { title: 'MESINBOOK', body: '', url: './#inbox' };
  try { if (e.data) data = { ...data, ...e.data.json() }; } catch (err) {}
  e.waitUntil(self.registration.showNotification(data.title || 'MESINBOOK', {
    body: data.body || '',
    icon: './logo.png',
    badge: './logo.png',
    data: { url: data.url || './#inbox' }
  }));
});

self.addEventListener('notificationclick', e => {
  e.notification.close();
  const target = (e.notification.data && e.notification.data.url) || './#inbox';
  e.waitUntil(clients.matchAll({ type: 'window', includeUncontrolled: true }).then(list => {
    for (const c of list) { if ('focus' in c) { c.focus(); if ('navigate' in c) c.navigate(target); return; } }
    if (clients.openWindow) return clients.openWindow(target);
  }));
});
