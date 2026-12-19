const net = require('node:net');

for (const [host, port] of [['rails', 3000], ['mailpit', 8025]]) {
  net.createServer(client => {
    const upstream = net.connect({ host, port });
    client.on('error', () => upstream.destroy());
    upstream.on('error', () => client.destroy());
    client.pipe(upstream).pipe(client);
  }).listen(port, '0.0.0.0');
}
