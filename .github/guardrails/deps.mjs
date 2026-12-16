// New-dependency guard: every package a pull request ADDS must exist in its public registry and be older than
// MIN_AGE_DAYS. AI assistants sometimes suggest packages that do not exist; attackers register those names
// ("slopsquatting"), and brand-new packages are where most malicious uploads live. Known, older packages pass.
//
//   BASE_REF=main node .github/guardrails/deps.mjs
//
// Settings (environment):
//   MIN_AGE_DAYS=14            how old the first release of a new package must be
//   DEPS_ALLOW="@acme/*,foo"   names or prefixes (ending in *) that skip the check: your own private packages
// Ecosystems: npm (package.json), PyPI (requirements*.txt, pyproject.toml), NuGet (*.csproj, *.fsproj,
// Directory.Packages.props). Others are not checked; Trivy still scans their lock files for known CVEs.
import { execFileSync } from 'node:child_process';
import { readFileSync, appendFileSync } from 'node:fs';

// ---------- parsing (pure, tested in deps.test.mjs) ----------
export function fromPackageJson(text) {
  let j; try { j = JSON.parse(text); } catch { return []; }
  const sections = ['dependencies', 'devDependencies', 'optionalDependencies', 'peerDependencies'];
  return sections.flatMap((s) => Object.entries(j[s] || {}))
    .filter(([, spec]) => typeof spec === 'string' && !/^(file:|link:|workspace:|git\+|github:|https?:)/.test(spec))
    .map(([name, spec]) => {
      if (!spec.startsWith('npm:')) return name;
      // an alias installs another package: "lodash": "npm:some-other@1.0.0" installs some-other
      const real = spec.slice(4);
      const at = real.lastIndexOf('@');
      return at > 0 ? real.slice(0, at) : real;
    });
}

export function fromRequirements(text) {
  return text.split('\n').map((l) => l.replace(/#.*/, '').trim())
    .filter((l) => l && !l.startsWith('-') && !l.includes('://') && !l.startsWith('.'))
    .map((l) => l.split(/[<>=!~;\[ @]/)[0].trim()).filter(Boolean).map(normPy);
}

// Only the places that really list packages: [project] dependencies, [project.optional-dependencies],
// [build-system] requires, [dependency-groups], PDM dev-dependencies, and Poetry's dependency tables.
// Other arrays (ruff rules, authors, classifiers) are not packages.
export function fromPyproject(text) {
  const out = [];
  const add = (spec) => {
    const name = spec.split(/[<>=!~;\[ @]/)[0].trim();
    if (/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(name)) out.push(normPy(name));
  };
  const arrayAt = (from) => { // the quoted strings of the array that starts at text[from] === '['
    let quote = null, cur = '', depth = 0;
    for (let i = from; i < text.length; i++) {
      const c = text[i];
      if (quote) { if (c === quote) { quote = null; if (depth === 1) add(cur); cur = ''; } else cur += c; }
      else if (c === '"' || c === "'") quote = c;
      else if (c === '[' || c === '{') depth++;
      else if (c === ']' || c === '}') { depth--; if (depth === 0) return; }
    }
  };
  const isArrayTable = (t, key) => (t === 'project' && key === 'dependencies') || (t === 'build-system' && key === 'requires')
    || t === 'project.optional-dependencies' || t === 'dependency-groups' || t === 'tool.pdm.dev-dependencies';
  const isPoetryTable = (t) => /^tool\.poetry\.(dependencies|dev-dependencies|group\.[^.]+\.dependencies)$/.test(t);
  let table = '', pos = 0;
  for (const line of text.split('\n')) {
    const header = line.match(/^\s*\[([^\[\]]+)\]\s*(#.*)?$/);
    const kv = line.match(/^\s*([A-Za-z0-9_.-]+|"[^"]+")\s*=\s*(.*)$/);
    if (header) table = header[1].trim();
    else if (kv) {
      const key = kv[1].replace(/"/g, '');
      if (isArrayTable(table, key) && kv[2].startsWith('[')) arrayAt(pos + line.indexOf('[', line.indexOf('=')));
      else if (isPoetryTable(table) && key.toLowerCase() !== 'python') add(key);
    }
    pos += line.length + 1;
  }
  return out;
}

export function fromDotnet(text) {
  return [...text.matchAll(/<Package(?:Reference|Version)\s+[^>]*?Include\s*=\s*"([^"]+)"/gi)].map((m) => m[1].toLowerCase());
}

export const normPy = (n) => n.toLowerCase().replace(/[-_.]+/g, '-');

const PARSERS = [
  { eco: 'npm', test: (f) => /(^|\/)package\.json$/.test(f) && !f.includes('node_modules/'), parse: fromPackageJson },
  { eco: 'pypi', test: (f) => /(^|\/)requirements[^/]*\.txt$/.test(f), parse: fromRequirements },
  { eco: 'pypi', test: (f) => /(^|\/)pyproject\.toml$/.test(f), parse: fromPyproject },
  { eco: 'nuget', test: (f) => /\.(cs|fs|vb)proj$|(^|\/)Directory\.Packages\.props$/.test(f), parse: fromDotnet },
];

export function collect(files, read) {
  const found = new Set();
  for (const f of files) for (const p of PARSERS) if (p.test(f)) for (const n of p.parse(read(f) || '')) found.add(`${p.eco}:${n}`);
  return found;
}

export function added(before, after) { return [...after].filter((k) => !before.has(k)).sort(); }

// write allow-list entries the way each registry's names are compared: NuGet ignores case, PyPI normalises
export function normalizePattern(eco, p) {
  const star = p.endsWith('*');
  const base = star ? p.slice(0, -1) : p;
  const n = eco === 'nuget' ? base.toLowerCase() : eco === 'pypi' ? base.toLowerCase().replace(/[-_.]+/g, '-') : base;
  return star ? `${n}*` : n;
}

export function allowed(name, patterns) {
  return patterns.some((p) => (p.endsWith('*') ? name.startsWith(p.slice(0, -1)) : name === p));
}

export function ageDays(isoDates, now = Date.now()) {
  const t = isoDates.map((d) => Date.parse(d)).filter((x) => !Number.isNaN(x) && new Date(x).getUTCFullYear() > 1900);
  return t.length ? Math.floor((now - Math.min(...t)) / 86400000) : null; // NuGet marks unlisted versions as 1900
}

// ---------- registries ----------
async function getJson(url) {
  for (let attempt = 1; attempt <= 3; attempt++) {
    try {
      const r = await fetch(url, { headers: { accept: 'application/json', 'user-agent': 'paved-road-deps-guard' } });
      if (r.status === 404) return null;
      if (r.ok) return await r.json();
    } catch { /* retry */ }
    await new Promise((s) => setTimeout(s, 1000 * attempt));
  }
  throw new Error(`registry did not answer: ${url}`);
}

const LOOKUP = {
  async npm(name) {
    const j = await getJson(`https://registry.npmjs.org/${name.replace('/', '%2F')}`);
    return j && ageDays([j.time?.created].filter(Boolean));
  },
  async pypi(name) {
    const j = await getJson(`https://pypi.org/pypi/${encodeURIComponent(name)}/json`);
    if (!j) return null;
    return ageDays(Object.values(j.releases || {}).flat().map((f) => f.upload_time_iso_8601));
  },
  async nuget(name) {
    const j = await getJson(`https://api.nuget.org/v3/registration5-gz-semver2/${encodeURIComponent(name)}/index.json`);
    if (!j?.items?.length) return null;
    const first = j.items[0].items ? j.items[0] : await getJson(j.items[0]['@id']);
    return ageDays((first?.items || []).map((i) => i.catalogEntry?.published));
  },
};

// ---------- main ----------
async function main() {
  const base = process.env.BASE_REF;
  if (!base) { console.log('No base branch (not a pull request): nothing to compare.'); return; }
  const minAge = Number(process.env.MIN_AGE_DAYS || 14);
  const allow = (process.env.DEPS_ALLOW || '').split(',').map((s) => s.trim()).filter(Boolean);
  const git = (...a) => execFileSync('git', a, { encoding: 'utf8', maxBuffer: 64 << 20 });
  const mergeBase = git('merge-base', 'HEAD', `origin/${base}`).trim();
  const before = collect(git('ls-tree', '-r', '--name-only', mergeBase).split('\n'), (f) => {
    try { return git('show', `${mergeBase}:${f}`); } catch { return ''; }
  });
  const after = collect(git('ls-files').split('\n'), (f) => { try { return readFileSync(f, 'utf8'); } catch { return ''; } });
  const fresh = added(before, after);
  if (!fresh.length) { console.log('No new packages in this pull request.'); return; }

  const rows = []; let bad = 0;
  for (const key of fresh) {
    const [eco, name] = [key.slice(0, key.indexOf(':')), key.slice(key.indexOf(':') + 1)];
    if (allowed(name, allow.map((p) => normalizePattern(eco, p)))) { rows.push([eco, name, 'allowed (DEPS_ALLOW)', '✅']); continue; }
    let age;
    try { age = await LOOKUP[eco](name); } catch (e) { rows.push([eco, name, `could not check: ${e.message}`, '❌']); bad++; continue; }
    if (age === null) { rows.push([eco, name, 'does not exist in the public registry', '❌']); bad++; }
    else if (age < minAge) { rows.push([eco, name, `first published ${age} day(s) ago (minimum ${minAge})`, '❌']); bad++; }
    else rows.push([eco, name, `first published ${age} days ago`, '✅']);
  }
  const table = ['| Registry | Package | Result | |', '|---|---|---|---|', ...rows.map((r) => `| ${r.join(' | ')} |`)].join('\n');
  console.log(table);
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `## New dependencies\n\n${table}\n`);
  if (bad) {
    console.log(`::error::${bad} new package(s) failed. A package that does not exist may be a name an AI invented; check the spelling and the project's page. A brand-new package: wait, or have the reviewer add it to DEPS_ALLOW after checking who publishes it.`);
    process.exit(1);
  }
}

if (import.meta.url === `file://${process.argv[1]}`) main().catch((e) => { console.error(e); process.exit(1); });
