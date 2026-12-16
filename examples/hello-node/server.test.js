import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { handle } from './server.mjs';

test('GET /health answers 200 with the version', async () => {
  process.env.APP_VERSION = 'abc1234';
  const server = createServer(handle).listen(0);
  const { port } = server.address();
  try {
    const res = await fetch(`http://127.0.0.1:${port}/health`);
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), { ok: true, version: 'abc1234' });
  } finally {
    server.close();
  }
});
