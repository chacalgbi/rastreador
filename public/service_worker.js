const APP_URL = '/';

self.addEventListener('push', function(event) {
  const notificationData = JSON.parse(event.data.text());

  const options = {
    body: notificationData.body,
    icon: notificationData.icon,
    data: { url: notificationData.url || APP_URL },
    actions: [
      { action: 'open', title: 'Abrir aplicação' },
      { action: 'dismiss', title: 'Dispensar' }
    ]
  };

  event.waitUntil(
    self.registration.showNotification(notificationData.title, options)
  );
});

self.addEventListener('notificationclick', function(event) {
  event.notification.close();

  if (event.action === 'dismiss') return;

  const targetUrl = new URL(event.notification.data?.url || APP_URL, self.location.origin).href;

  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clientList) => {
      for (const client of clientList) {
        if (new URL(client.url).origin === self.location.origin && 'focus' in client) {
          return client.focus();
        }
      }
      return clients.openWindow(targetUrl);
    })
  );
});