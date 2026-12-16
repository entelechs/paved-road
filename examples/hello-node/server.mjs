// The smallest app that meets the pipeline's contract: listens on $PORT and answers GET /health with its version.
// The template repository's own CI builds, tests, scans and starts it on every pull request.
import { createServer } from 'node:http';

export function handle(req, res) {
  if (req.method === 'GET' && req.url === '/health') {
    res.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'no-store' });
    return res.end(JSON.stringify({ ok: true, version: process.env.APP_VERSION || 'dev' }));
  }
  res.writeHead(200, { 'content-type': 'text/plain; charset=utf-8' });
  res.end('Hello from the paved road.\n');
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const port = Number(process.env.PORT || 8080);
  createServer(handle).listen(port, () => console.log(`listening on ${port}`));
}
