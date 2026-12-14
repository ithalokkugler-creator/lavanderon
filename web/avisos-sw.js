/* Só serve para mostrar o aviso "Sua roupa está pronta" no Chrome do Android,
   que não aceita notificação direto da página. Não guarda nem intercepta nada. */
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));
self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  e.waitUntil((async () => {
    const abas = await self.clients.matchAll({type: 'window', includeUncontrolled: true});
    if (abas.length) return abas[0].focus();
    return self.clients.openWindow(new URL('./', self.location.href).href);
  })());
});
