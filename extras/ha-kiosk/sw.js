// Minimal service worker: caches the app shell so it starts instantly; HA itself is always fetched live.
// Caches are shared by everything on the Home Assistant origin, so this worker
// only ever touches its own, named with this prefix.
const CACHE_PREFIX = 'ha-kiosk-';
const CACHE = CACHE_PREFIX + 'v2';
const SHELL = ['/local/ha-kiosk/index.html', '/local/ha-kiosk/manifest.webmanifest'];
self.addEventListener('install', (e) => { e.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL))); self.skipWaiting(); });
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k.startsWith(CACHE_PREFIX) && k !== CACHE).map((k) => caches.delete(k)))));
  self.clients.claim();
});
self.addEventListener('fetch', (e) => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || !SHELL.includes(u.pathname)) return;
  // network first, fall back to cache when offline
  e.respondWith(fetch(e.request).then((r) => { const c = r.clone(); caches.open(CACHE).then((x) => x.put(e.request, c)); return r; })
    .catch(() => caches.match(e.request)));
});
