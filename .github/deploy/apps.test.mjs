import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { glob, lastTag, parseYaml, readApps, select, single, touches } from './apps.mjs';

const FILE = `
# two apps and a shared package
shared:
  - packages/**
  - package-lock.json
apps:
  - name: shop          # Next.js
    dir: apps/shop
    context: .
    target: app
    port: 3000
    health: /api/health
    migrate:
      command: npm run db:migrate
      target: tools
    seed: "npm run db:seed"
  - name: fleet
    dir: ./apps/fleet/
    shared: [docs/fleet/**]
`;

test('reads the YAML subset', () => {
  const d = parseYaml(FILE);
  assert.deepEqual(d.shared, ['packages/**', 'package-lock.json']);
  assert.equal(d.apps[0].port, 3000);
  assert.deepEqual(d.apps[0].migrate, { command: 'npm run db:migrate', target: 'tools' });
  assert.equal(d.apps[0].seed, 'npm run db:seed');
  assert.deepEqual(d.apps[1].shared, ['docs/fleet/**']);
});

test('a list at the same indentation as its key', () => {
  assert.deepEqual(parseYaml('apps:\n- name: a\n  dir: x\nshared:\n- y\n'), { apps: [{ name: 'a', dir: 'x' }], shared: ['y'] });
});

test('refuses YAML it does not read', () => {
  assert.throws(() => parseYaml('apps: &x\n'), /YAML feature/);
  assert.throws(() => parseYaml('apps:\n  - name: a\n    migrate: |\n      x\n'), /YAML feature/);
  assert.throws(() => parseYaml('apps:\n\t- name: a\n'), /tabs/);
  assert.throws(() => parseYaml('a: 1\na: 2\n'), /twice/);
});

test('fills in the defaults', () => {
  const { apps } = readApps(parseYaml(FILE));
  assert.deepEqual(apps[0], {
    name: 'shop', dir: 'apps/shop', dockerfile: 'apps/shop/Dockerfile', context: '.', target: 'app', port: '3000',
    health: '/api/health', kind: '', migrate: 'npm run db:migrate', migrate_target: 'tools', seed: 'npm run db:seed', ci: '', shared: [],
  });
  assert.equal(apps[1].dir, 'apps/fleet');
  assert.equal(apps[1].context, 'apps/fleet');
  assert.equal(apps[1].port, '');
  assert.equal(readApps({ apps: [{ name: 'a', dir: 'x', migrate: 'npm run migrate' }] }).apps[0].migrate, 'npm run migrate');
});

test('rejects what could escape or break names', () => {
  const bad = (app, re) => assert.throws(() => readApps({ apps: [{ name: 'a', dir: 'x', ...app }] }), re);
  bad({ name: 'Shop' }, /lowercase/);
  bad({ name: 'a; rm -rf /' }, /lowercase/);
  bad({ dir: '../other' }, /inside the repository/);
  bad({ dir: '/etc' }, /inside the repository/);
  bad({ dockerfile: 'x/../../y' }, /inside the repository/);
  bad({ port: 'eighty' }, /port/);
  bad({ health: 'health' }, /path like/);
  bad({ health: '/h?x=$(id)' }, /path like/);
  bad({ kind: 'vm' }, /container, site or source/);
  bad({ target: 'a b' }, /stage name/);
  bad({ migrate: { command: 'x', image: 'y' } }, /unknown field/);
  bad({ seed: 'a\nb' }, /one-line/);
  bad({ colour: 'blue' }, /unknown field "colour"/);
  assert.throws(() => readApps({ apps: [{ name: 'a', dir: 'x' }, { name: 'a', dir: 'y' }] }), /twice/);
  assert.throws(() => readApps({ apps: [] }), /at least one/);
  assert.throws(() => readApps({ app: [] }), /unknown key/);
});

test('globs', () => {
  assert.ok(glob('packages/**').test('packages/ui/src/a.ts'));
  assert.ok(glob('packages').test('packages/ui/a.ts'));
  assert.ok(glob('**/*.md').test('docs/a/b.md'));
  assert.ok(glob('**/*.md').test('b.md'));
  assert.ok(glob('package-lock.json').test('package-lock.json'));
  assert.ok(!glob('package-lock.json').test('apps/shop/package-lock.json'));
  assert.ok(!glob('apps/*.ts').test('apps/x/y.ts'));
  assert.ok(glob('apps/*.ts').test('apps/y.ts'));
  assert.ok(glob('./packages/*/src/**').test('packages/ui/src/a/b.ts'));
  assert.ok(!glob('packages/*/src/**').test('packages/ui/test/a.ts'));
  assert.ok(glob('packages/**/index.?s').test('packages/index.js'));
  assert.ok(!glob('packages/**/index.?s').test('packages/a/index.mjs'));
  assert.ok(glob('*.config.*').test('vite.config.ts'));
  assert.ok(!glob('*.config.*').test('apps/vite.config.ts'));
  assert.ok(!glob('packages').test('packages-old/a.ts'));
  // regular expression characters are plain text in a glob
  assert.ok(glob('a+b/(x).[ts]').test('a+b/(x).[ts]'));
  assert.ok(!glob('a.b').test('axb'));
});

test('which apps a change touches', () => {
  const cfg = readApps(parseYaml(FILE));
  const [shop, fleet] = cfg.apps;
  assert.ok(touches(shop, 'apps/shop/page.tsx', cfg.shared));
  assert.ok(!touches(fleet, 'apps/shop/page.tsx', cfg.shared));
  assert.ok(!touches(shop, 'apps/shopping/x', cfg.shared));
  assert.ok(touches(fleet, 'packages/ui/button.tsx', cfg.shared));
  assert.ok(touches(fleet, 'docs/fleet/a.md', cfg.shared));
  assert.ok(!touches(shop, 'docs/fleet/a.md', cfg.shared));
  assert.ok(touches(shop, 'apps.yml', cfg.shared));
  assert.ok(touches(shop, '.github/workflows/ci.yml', cfg.shared));
  assert.ok(!touches(shop, 'README.md', cfg.shared));
});

test('the matrix: changed apps, all, or named ones', () => {
  const cfg = readApps(parseYaml(FILE));
  const names = (l) => l.map((a) => a.name);
  assert.deepEqual(names(select(cfg, { changed: ['apps/fleet/x.js'] })), ['fleet']);
  assert.deepEqual(names(select(cfg, { changed: ['README.md'] })), []);
  assert.deepEqual(names(select(cfg, { changed: ['package-lock.json'] })), ['shop', 'fleet']);
  assert.deepEqual(names(select(cfg, {})), ['shop', 'fleet']); // no list of changes: everything
  assert.deepEqual(names(select(cfg, { only: 'all', changed: [] })), ['shop', 'fleet']);
  const named = select(cfg, { only: 'fleet', changed: [] });
  assert.deepEqual(names(named), ['fleet']);
  assert.equal(named[0].changed, false);
  assert.equal('shared' in named[0], false);
  assert.throws(() => select(cfg, { only: 'shop,nope' }), /no app named nope/);
  // release: changed since each app's own last release
  const since = { shop: ['apps/fleet/x'], fleet: null };
  assert.deepEqual(names(select(cfg, { changedSince: (a) => since[a.name] })), ['fleet']);
});

test('the last release tag of an app', () => {
  const tags = ['release-3', 'release-shop-9', 'release-shop-10', 'release-shop-a-11', 'release-fleet-2'];
  assert.equal(lastTag('shop', tags), 'release-shop-10');
  assert.equal(lastTag('shop-a', tags), 'release-shop-a-11');
  assert.equal(lastTag('web', tags), '');
  assert.equal(lastTag('fleet', [...tags, 'release-fleet-2x', 'release-fleet-', 'xrelease-fleet-9']), 'release-fleet-2');
});

test('without apps.yml: one app, the variables decide as before', () => {
  assert.deepEqual(single('examples/hello-node')[0].dir, 'examples/hello-node');
  assert.equal(single('')[0].dir, '.');
  assert.equal(single('.')[0].name, '');
  const dir = mkdtempSync(join(tmpdir(), 'apps-'));
  const outFile = join(dir, 'out');
  writeFileSync(outFile, '');
  execFileSync('node', [new URL('./apps.mjs', import.meta.url).pathname, 'matrix'], { cwd: dir, env: { ...process.env, APP_DIR: 'web', GITHUB_OUTPUT: outFile } });
  const out = execFileSync('cat', [outFile], { encoding: 'utf8' });
  assert.match(out, /^multi=false$/m);
  assert.match(out, /^list=\[\{"name":"","dir":"web"/m);
});

test('the command line, with apps.yml and a list of changed files', () => {
  const dir = mkdtempSync(join(tmpdir(), 'apps-'));
  writeFileSync(join(dir, 'apps.yml'), FILE);
  writeFileSync(join(dir, 'changed'), 'apps/shop/a.ts\n');
  const outFile = join(dir, 'out');
  writeFileSync(outFile, '');
  const run = (env) => execFileSync('node', [new URL('./apps.mjs', import.meta.url).pathname, ...(env.ARGS || ['matrix'])],
    { cwd: dir, encoding: 'utf8', env: { ...process.env, GITHUB_OUTPUT: outFile, ...env } });
  run({ CHANGED_FILES: join(dir, 'changed') });
  const out = execFileSync('cat', [outFile], { encoding: 'utf8' });
  assert.match(out, /^names=shop$/m);
  assert.match(out, /^multi=true$/m);
  assert.match(out, /^any=true$/m);
  assert.equal(JSON.parse(run({ ARGS: ['get', 'fleet'] })).dir, 'apps/fleet');
  assert.throws(() => run({ ARGS: ['get', 'nope'] }));
});
