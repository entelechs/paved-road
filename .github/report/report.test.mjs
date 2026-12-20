import { test } from 'node:test';
import assert from 'node:assert/strict';
import { monthRange, parseRelease, fourEyes, inRange, table, aiAgent, appOf, perApp } from './report.mjs';

test('month range: given and default (previous month, across a year)', () => {
  const r = monthRange('2026-02');
  assert.equal(r.first, '2026-02-01'); assert.equal(r.last, '2026-02-28'); assert.equal(r.label, '2026-02');
  assert.equal(monthRange(undefined, new Date('2027-01-05T00:00:00Z')).label, '2026-12');
  assert.throws(() => monthRange('2026-13'));
});

test('release tag message', () => {
  const m = 'Released by alice: new dealer prices\nImage: acr.azurecr.io/shop@sha256:ab\nChanges since: release-6\nRun: https://github.com/o/r/actions/runs/1';
  assert.deepEqual(parseRelease(m), { by: 'alice', reason: 'new dealer prices', image: 'acr.azurecr.io/shop@sha256:ab', since: 'release-6', run: 'https://github.com/o/r/actions/runs/1' });
});

test('four eyes: latest review counts, own approval does not', () => {
  assert.equal(fourEyes('alice', [{ user: { login: 'alice' }, state: 'APPROVED' }]).ok, false);
  const r = fourEyes('alice', [
    { user: { login: 'bob' }, state: 'APPROVED' }, { user: { login: 'carol' }, state: 'APPROVED' },
    { user: { login: 'carol' }, state: 'CHANGES_REQUESTED' }, { user: { login: 'bob' }, state: 'COMMENTED' },
  ]);
  assert.deepEqual(r, { ok: true, approvers: ['bob'] });
});

test('in range and table', () => {
  const r = monthRange('2026-11');
  assert.equal(inRange('2026-11-30T23:59:59Z', r), true);
  assert.equal(inRange('2026-12-01T00:00:00Z', r), false);
  assert.equal(table(['a'], []), '_None._\n');
  assert.match(table(['a', 'b'], [['x|y', 'z']]), /x\\\|y/);
});

test('approvals by bots and AI agents do not count as four eyes', () => {
  const r = fourEyes('copilot-swe-agent[bot]', [
    { user: { login: 'coderabbitai[bot]', type: 'Bot' }, state: 'APPROVED' },
    { user: { login: 'claude[bot]', type: 'Bot' }, state: 'APPROVED' },
  ]);
  assert.equal(r.ok, false);
  const human = fourEyes('copilot-swe-agent[bot]', [{ user: { login: 'bob', type: 'User' }, state: 'APPROVED' }]);
  assert.deepEqual(human.approvers, ['bob']);
});

test('AI agents are recognised by their app login', () => {
  assert.equal(aiAgent('chatgpt-codex-connector[bot]'), 'Codex');
  assert.equal(aiAgent('Copilot'), 'Copilot');
  assert.equal(aiAgent('alice'), '');
  assert.equal(aiAgent('acme-ai[bot]', 'acme-ai[bot]'), 'acme-ai[bot]');
});

test('releases per app (apps.yml tags release-<app>-<n>)', () => {
  assert.equal(appOf('release-12'), '');
  assert.equal(appOf('release-shop-12'), 'shop');
  assert.equal(appOf('release-shop-a-3'), 'shop-a');
  assert.equal(perApp([{ tag: 'release-1' }]), '');
  assert.equal(perApp([{ tag: 'release-shop-2' }, { tag: 'release-fleet-3' }, { tag: 'release-shop-4' }]), 'shop 2, fleet 1');
});
