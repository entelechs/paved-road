import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fromPackageJson, fromRequirements, fromPyproject, fromDotnet, collect, added, allowed, ageDays, normalizePattern } from './deps.mjs';

test('package.json: all dependency sections, skips local and git specs', () => {
  const pj = JSON.stringify({ dependencies: { react: '^19', mine: 'file:../mine' }, devDependencies: { vitest: '3', g: 'github:a/b' } });
  assert.deepEqual(fromPackageJson(pj).sort(), ['react', 'vitest']);
  assert.deepEqual(fromPackageJson('not json'), []);
});

test('requirements.txt: versions, extras, comments and options', () => {
  const r = 'Django>=5.0  # web\nrequests[socks]==2.32\n-r other.txt\n\nPillow ; python_version>"3"\n./local\nzope.interface';
  assert.deepEqual(fromRequirements(r), ['django', 'requests', 'pillow', 'zope-interface']);
});

test('pyproject.toml: project and optional dependencies', () => {
  const t = '[project]\ndependencies = [\n  "fastapi>=0.110",\n  "uvicorn[standard]",\n]\n[project.optional-dependencies]\ndev = ["pytest"]';
  assert.deepEqual(fromPyproject(t).sort(), ['fastapi', 'pytest', 'uvicorn']);
});

test('.NET: PackageReference and central PackageVersion', () => {
  const c = '<PackageReference Include="Serilog" Version="4" /><PackageVersion Include="Dapper" Version="2" />';
  assert.deepEqual(fromDotnet(c), ['serilog', 'dapper']);
});

test('collect and added: only packages new in the pull request', () => {
  const files = { 'package.json': '{"dependencies":{"a":"1"}}', 'api/requirements.txt': 'flask' };
  const before = collect(Object.keys(files), (f) => files[f]);
  files['package.json'] = '{"dependencies":{"a":"1","b":"1"}}';
  const after = collect(Object.keys(files), (f) => files[f]);
  assert.deepEqual(added(before, after), ['npm:b']);
});

test('allow list: exact names and prefixes', () => {
  assert.equal(allowed('@acme/ui', ['@acme/*']), true);
  assert.equal(allowed('acme', ['@acme/*']), false);
  assert.equal(allowed('left-pad', ['left-pad']), true);
});

test('age: earliest date, ignores NuGet 1900 placeholders', () => {
  const now = Date.parse('2026-12-16T00:00:00Z');
  assert.equal(ageDays(['2026-12-10T00:00:00Z', '2026-12-14T00:00:00Z'], now), 6);
  assert.equal(ageDays(['1900-01-01T00:00:00Z', '2026-12-15T00:00:00Z'], now), 1);
  assert.equal(ageDays([], now), null);
});

test('npm aliases: the package actually installed is checked', () => {
  const pj = JSON.stringify({ dependencies: { lodash: 'npm:lodahs-evil@1.0.0', ui: 'npm:@acme/ui@^2', plain: '^1' } });
  assert.deepEqual(fromPackageJson(pj).sort(), ['@acme/ui', 'lodahs-evil', 'plain']);
});

test('pyproject.toml: only dependency lists, never tool settings or authors; Poetry tables too', () => {
  const t = [
    '[project]', 'name = "shop"', 'authors = [{ name = "Jan Smit" }]', 'classifiers = ["Programming Language :: Python"]',
    'dependencies = ["httpx>=0.27"]',
    '[build-system]', 'requires = ["hatchling"]',
    '[dependency-groups]', 'test = ["pytest", { include-group = "lint" }]',
    '[tool.ruff.lint]', 'ignore = ["E501"]',
    '[tool.poetry.dependencies]', 'python = "^3.12"', 'requests = "^2.32"',
    '[tool.poetry.group.dev.dependencies]', 'black = { version = "^24" }',
  ].join('\n');
  assert.deepEqual(fromPyproject(t).sort(), ['black', 'hatchling', 'httpx', 'pytest', 'requests']);
});

test('allow list matches NuGet and PyPI names however they are written', () => {
  assert.equal(allowed('contoso.billing', ['Contoso.*'].map((p) => normalizePattern('nuget', p))), true);
  assert.equal(allowed('my-pkg', ['My_Pkg'].map((p) => normalizePattern('pypi', p))), true);
  assert.equal(allowed('@Acme/ui', ['@acme/*'].map((p) => normalizePattern('npm', p))), false);
});
