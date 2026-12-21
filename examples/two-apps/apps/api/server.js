// The api app of the two-apps example: $PORT, and GET /health with the version.
import { createServer } from 'node:http';
import { greeting } from '../../packages/greeting/index.js';

export function handle(req, res) {
  if (req.method === 'GET' && req.url === '/health') {
    res.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'no-store' });
    return res.end(JSON.stringify({ ok: true, version: process.env.APP_VERSION || 'dev' }));
  }
  res.writeHead(200, { 'content-type': 'text/plain; charset=utf-8' });
  res.end(`${greeting('api')}\n`);
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const port = Number(process.env.PORT || 8080);
  createServer(handle).listen(port, () => console.log(`api listening on ${port}`));
}
