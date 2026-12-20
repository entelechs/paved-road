import { test } from 'node:test';
import assert from 'node:assert/strict';
import { handle } from './server.js';

const call = (url) => new Promise((resolve) => {
  const res = { status: 0, body: '', writeHead(s) { this.status = s; }, end(b) { this.body = b; resolve(this); } };
  handle({ method: 'GET', url }, res);
});

test('/api/health reports the version', async () => {
  process.env.APP_VERSION = 'abc1234';
  const r = await call('/api/health');
  assert.equal(r.status, 200);
  assert.equal(JSON.parse(r.body).version, 'abc1234');
});

test('the page uses the shared package', async () => {
  assert.match((await call('/')).body, /Hello from web/);
});
