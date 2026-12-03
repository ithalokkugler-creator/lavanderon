/* Configuração pública gerada no build, do mesmo projeto usado pelo app. */
importScripts('./firebase-messaging-config.js');
importScripts('https://www.gstatic.com/firebasejs/10.13.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.13.2/firebase-messaging-compat.js');

firebase.initializeApp(self.firebaseConfig);
// Mensagens com notification são exibidas automaticamente pelo SDK em segundo plano.
firebase.messaging();
