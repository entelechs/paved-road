import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseModelSpec, parseModelList, parseDiff, renderDiff, cluster, snapLine, shouldFail, commentableFromPatches, clusterBody } from './lib.mjs';

const DIFF = `diff --git a/src/a.ts b/src/a.ts
index 1..2 100644
--- a/src/a.ts
+++ b/src/a.ts
@@ -10,4 +10,5 @@ function x() {
 const a = 1;
-const b = 2;
+const b = 3;
+const c = 4;
 return a;
diff --git a/package-lock.json b/package-lock.json
--- a/package-lock.json
+++ b/package-lock.json
@@ -1 +1 @@
-{}
+{"x":1}
diff --git a/old.ts b/old.ts
deleted file mode 100644
--- a/old.ts
+++ /dev/null
@@ -1 +0,0 @@
-gone
`;

test('model specs: provider before the first colon', () => {
  assert.deepEqual(parseModelSpec('anthropic:claude-opus-5-5'), { provider: 'anthropic', model: 'claude-opus-5-5', id: 'anthropic:claude-opus-5-5' });
  assert.equal(parseModelSpec('compatible:llama3.1:70b').model, 'llama3.1:70b');
  assert.throws(() => parseModelSpec('gpt'), /provider:model/);
  assert.throws(() => parseModelSpec('openai:'), /provider:model/);
});

test('model list: lines, commas and comments', () => {
  const l = parseModelList('anthropic:a  # main\n\nopenai:b, google:c\n# off:d');
  assert.deepEqual(l.map((m) => m.id), ['anthropic:a', 'openai:b', 'google:c']);
});

test('diff: new-side line numbers, commentable lines, deleted files dropped', () => {
  const files = parseDiff(DIFF);
  assert.deepEqual(files.map((f) => f.path), ['src/a.ts', 'package-lock.json']);
  const a = files[0];
  assert.deepEqual([...a.commentable].sort((x, y) => x - y), [10, 11, 12, 13]);
  assert.ok(a.lines.some((l) => l === '   11 + const b = 3;'));
  assert.ok(a.lines.some((l) => l === '      - const b = 2;'));
});

test('render: skips lockfiles and respects the budget', () => {
  const files = parseDiff(DIFF);
  const r = renderDiff(files);
  assert.match(r.text, /### src\/a\.ts/);
  assert.deepEqual(r.skipped, ['package-lock.json']);
  const tiny = renderDiff(files, 10);
  assert.deepEqual(tiny.cut, ['src/a.ts']);
});

test('github patches → commentable lines', () => {
  const m = commentableFromPatches([{ filename: 'src/a.ts', status: 'modified', patch: '@@ -1,2 +1,3 @@\n a\n+b\n c' }, { filename: 'x', status: 'removed', patch: '@@ -1 +0,0 @@\n-x' }]);
  assert.deepEqual([...m.get('src/a.ts')], [1, 2, 3]);
  assert.equal(m.has('x'), false);
});

test('cluster: nearby findings from different models merge, severity is the max', () => {
  const c = cluster([
    { model: 'anthropic:a', findings: [{ path: 'f.ts', line: 10, severity: 'major', title: 'SQL injection', detail: 'd' }] },
    { model: 'openai:b', findings: [{ path: 'f.ts', line: 12, severity: 'blocker', title: 'Unescaped query', detail: 'd' }, { path: 'g.ts', line: 1, severity: 'minor', title: 'x', detail: 'd' }] },
  ]);
  assert.equal(c.length, 2);
  assert.equal(c[0].severity, 'blocker');
  assert.equal(c[0].line, 12);
  assert.deepEqual(c[0].models, ['anthropic:a', 'openai:b']);
  assert.match(clusterBody(c[0], 2), /2\/2 models.*independent agreement/);
});

test('snapLine: exact, nearby, or nothing', () => {
  const s = new Set([5, 6, 20]);
  assert.equal(snapLine(s, 6), 6);
  assert.equal(snapLine(s, 8), 6);
  assert.equal(snapLine(s, 13), null);
  assert.equal(snapLine(undefined, 1), null);
});

test('fail policy: advisory by default, blockers with enough agreement fail', () => {
  const c = [{ severity: 'blocker', models: ['a', 'b'], items: [{ model: 'a', severity: 'blocker' }, { model: 'b', severity: 'major' }] }];
  assert.equal(shouldFail(c), false);
  assert.equal(shouldFail(c, 'blocker', 1), true);
  assert.equal(shouldFail(c, 'blocker', 2), false, 'only one model called it a blocker');
  c[0].items[1].severity = 'blocker';
  assert.equal(shouldFail(c, 'blocker', 2), true);
});

import { resolveCompatible, extractJson, COMPATIBLE_PRESETS } from './lib.mjs';

test('kimi, deepseek and others each use their own key and address', () => {
  const env = { MOONSHOT_API_KEY: 'k1', DEEPSEEK_API_KEY: 'k2', MOONSHOT_BASE_URL: 'https://api.moonshot.cn/v1' };
  const kimi = resolveCompatible('kimi', env);
  assert.equal(kimi.provider, 'moonshot');
  assert.equal(kimi.apiKey, 'k1');
  assert.equal(kimi.baseURL, 'https://api.moonshot.cn/v1'); // region override
  const ds = resolveCompatible('deepseek', env);
  assert.equal(ds.baseURL, COMPATIBLE_PRESETS.deepseek.baseURL);
  assert.deepEqual(ds.missing, []);
  assert.deepEqual(resolveCompatible('glm', env).missing, ['ZAI_API_KEY']);
  assert.equal(resolveCompatible('anthropic', env), null); // native providers are not compatible presets
});

test('the generic compatible endpoint still works', () => {
  const c = resolveCompatible('compatible', { OPENAI_COMPATIBLE_BASE_URL: 'http://ollama:11434/v1', OPENAI_COMPATIBLE_STRUCTURED: 'false' });
  assert.equal(c.baseURL, 'http://ollama:11434/v1');
  assert.equal(c.structured, false);
  assert.deepEqual(resolveCompatible('compatible', {}).missing, ['OPENAI_COMPATIBLE_BASE_URL']);
});

test('JSON from reasoning models: thinking and code fences are ignored', () => {
  const text = '<think>the {braces} here are not the answer</think>\n```json\n{"verdict":"approve","summary":"ok","findings":[]}\n```';
  assert.equal(extractJson(text).verdict, 'approve');
  assert.throws(() => extractJson('no json'));
});
