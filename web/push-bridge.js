// Carregado somente após o usuário acessar as preferências de push.
(() => {
  let messaging, api;
  const key = uid => `lavanderon.push.${uid}`;
  async function iniciar(projectId, appId, senderId, apiKey) {
    await import(new URL('firebase-messaging-config.js', document.baseURI));
    const cfg = self.firebaseConfig;
    if (!cfg || cfg.projectId !== projectId || cfg.appId !== appId ||
        cfg.messagingSenderId !== senderId || cfg.apiKey !== apiKey) {
      throw new Error('Configuração de notificações diferente do aplicativo.');
    }
    if (messaging) return;
    const [app, msg] = await Promise.all([
      import('https://www.gstatic.com/firebasejs/10.13.2/firebase-app.js'),
      import('https://www.gstatic.com/firebasejs/10.13.2/firebase-messaging.js'),
    ]);
    if (!self.firebaseConfig || !await msg.isSupported()) throw new Error('Push indisponível neste navegador.');
    const fb = app.getApps().find(x => x.name === 'lavanderon-push') || app.initializeApp(self.firebaseConfig, 'lavanderon-push');
    messaging = msg.getMessaging(fb); api = msg;
    msg.onMessage(messaging, () => window.dispatchEvent(new Event('lavanderon-push-foreground')));
  }
  self.lavanderonPush = {
    ativo: uid => localStorage.getItem(key(uid)) !== null,
    tokenSalvo: uid => localStorage.getItem(key(uid)) || '',
    guardar: (uid, token) => localStorage.setItem(key(uid), token),
    esquecer: uid => localStorage.removeItem(key(uid)),
    async obter(vapid, projectId, appId, senderId, apiKey) {
      await iniciar(projectId, appId, senderId, apiKey);
      if (Notification.permission !== 'granted') throw new Error('Permissão de notificações não concedida.');
      const worker = await navigator.serviceWorker.register(new URL('firebase-messaging-sw.js', document.baseURI), {scope: new URL('firebase-cloud-messaging-push-scope', document.baseURI).pathname});
      return await api.getToken(messaging, {vapidKey: vapid, serviceWorkerRegistration: worker}) || '';
    },
    async excluir(projectId, appId, senderId, apiKey) { await iniciar(projectId, appId, senderId, apiKey); await api.deleteToken(messaging); },
  };
})();
