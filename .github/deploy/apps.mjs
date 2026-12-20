// Several apps in one repository. Reads apps.yml (optional, in the repository root) and tells the workflows which
// apps to build, check, preview and release, as a JSON list for a job matrix. Without apps.yml there is one app,
// the folder in APP_DIR, exactly as before.
//
//   node .github/deploy/apps.mjs matrix      → list, names, multi, any (step outputs; the list is also printed)
//   node .github/deploy/apps.mjs get <name>  → that app's entry, as JSON
//
// Inputs (environment):
//   APPS_FILE      default apps.yml
//   APP_DIR        the single app's folder when there is no apps.yml (default .)
//   ONLY           '' = changed apps, 'all', or names separated by commas
//   CHANGED_FILES  a file with the changed paths, one per line (pull requests); unset = every app counts as changed
//   SINCE_TAGS=1   per app: changed since its last release tag release-<app>-<n> (git history needed)
//
// apps.yml is read with a small YAML reader (no packages): keys, lists, quoted or plain strings and numbers. See
// docs/pipeline.md for the fields.
import { execFileSync } from 'node:child_process';
import { appendFileSync, existsSync, readFileSync } from 'node:fs';

// ---------- the YAML subset ----------
const fail = (msg) => { throw new Error(`apps.yml: ${msg}`); };

function stripComment(line) {
  let q = null;
  for (let i = 0; i < line.length; i++) {
    const c = line[i];
    if (q) { if (c === q && line[i - 1] !== '\\') q = null; continue; }
    if (c === '"' || c === "'") q = c;
    else if (c === '#' && (i === 0 || /\s/.test(line[i - 1]))) return line.slice(0, i);
  }
  return line;
}

function scalar(raw, at) {
  const s = raw.trim();
  if (s === '' || s === '~' || s === 'null') return null;
  if (/^["']/.test(s)) {
    const q = s[0];
    if (s.length < 2 || s[s.length - 1] !== q) fail(`line ${at}: unclosed quote`);
    const body = s.slice(1, -1);
    return q === "'" ? body.replace(/''/g, "'") : body.replace(/\\(["\\n])/g, (_, c) => (c === 'n' ? '\n' : c));
  }
  if (s.startsWith('[')) {
    if (!s.endsWith(']')) fail(`line ${at}: a list in [ ] must end on the same line`);
    const inner = s.slice(1, -1).trim();
    return inner ? inner.split(',').map((x) => scalar(x, at)) : [];
  }
  if (/^[|>&*!{%@`]/.test(s)) fail(`line ${at}: "${s.slice(0, 20)}" uses a YAML feature this reader does not support (block text, anchors, tags, { } maps). Use plain keys, lists and quoted strings.`);
  if (s === 'true') return true;
  if (s === 'false') return false;
  if (/^-?\d+$/.test(s)) return Number(s);
  return s;
}

export function parseYaml(text) {
  const lines = [];
  text.split('\n').forEach((l, i) => {
    if (/^\s*\t/.test(l)) fail(`line ${i + 1}: use spaces, not tabs`);
    const t = stripComment(l).replace(/\s+$/, '');
    if (t.trim() === '' || t.trim() === '---') return;
    lines.push({ indent: t.length - t.trimStart().length, text: t.trim(), at: i + 1 });
  });
  let pos = 0;
  const keyValue = (text, at) => {
    const m = text.match(/^("[^"]*"|'[^']*'|[^:]+?):(\s+(.*))?$/);
    if (!m) fail(`line ${at}: expected "key: value", got "${text}"`);
    return [String(scalar(m[1], at)), m[3]];
  };
  function block(indent) {
    if (pos >= lines.length || lines[pos].indent < indent) return null;
    const isList = lines[pos].text === '-' || lines[pos].text.startsWith('- ');
    const own = lines[pos].indent;
    const res = isList ? [] : {};
    while (pos < lines.length && lines[pos].indent === own) {
      const { text, at } = lines[pos];
      if (isList) {
        if (!(text === '-' || text.startsWith('- '))) break; // the list ends; the key after it belongs to the map around it
        const rest = text.slice(1).trim();
        pos++;
        if (rest === '') { res.push(block(own + 1)); continue; }
        if (/^("[^"]*"|'[^']*'|[^:"'[]+?):(\s|$)/.test(rest)) {
          // "- key: value" starts a map; its other keys are indented like "key"
          const item = {};
          const [k, v] = keyValue(rest, at);
          const inner = own + 2;
          item[k] = v === undefined || v === '' ? block(inner + 1) : scalar(v, at);
          while (pos < lines.length && lines[pos].indent === inner && !lines[pos].text.startsWith('- ')) {
            const [k2, v2] = keyValue(lines[pos].text, lines[pos].at);
            pos++;
            item[k2] = v2 === undefined || v2 === '' ? block(inner + 1) : scalar(v2, lines[pos - 1].at);
          }
          res.push(item);
        } else res.push(scalar(rest, at));
      } else {
        if (text.startsWith('- ')) fail(`line ${at}: a list item where a "key: value" was expected`);
        const [k, v] = keyValue(text, at);
        if (k in res) fail(`line ${at}: "${k}" appears twice`);
        pos++;
        // a list may sit at the same indentation as its key ("apps:" then "- name: ...")
        const sameLevelList = pos < lines.length && lines[pos].indent === own && /^-( |$)/.test(lines[pos].text);
        res[k] = v === undefined || v === '' ? (sameLevelList ? block(own) : block(own + 1)) : scalar(v, at);
      }
    }
    if (pos < lines.length && lines[pos].indent > own) fail(`line ${lines[pos].at}: unexpected indentation`);
    return res;
  }
  const doc = block(0);
  if (pos < lines.length) fail(`line ${lines[pos].at}: unexpected "${lines[pos].text}" (check the indentation)`);
  return doc;
}

// ---------- the apps ----------
const APP_KEYS = ['name', 'dir', 'dockerfile', 'context', 'target', 'port', 'health', 'kind', 'migrate', 'seed', 'ci', 'shared'];
const NAME = /^[a-z][a-z0-9-]{0,29}$/;
const PATHLIKE = /^[A-Za-z0-9._@+-][A-Za-z0-9._@+\/-]*$/;
const cleanPath = (p, what) => {
  if (typeof p !== 'string' || !p) fail(`${what} must be a path`);
  const c = p.replace(/^\.\//, '').replace(/\/+$/, '') || '.';
  if (c !== '.' && (!PATHLIKE.test(c) || c.split('/').includes('..'))) fail(`${what} "${p}" must be a path inside the repository, without ..`);
  return c;
};
const list = (v, what) => {
  if (v == null) return [];
  if (!Array.isArray(v) || v.some((x) => typeof x !== 'string')) fail(`${what} must be a list of paths or patterns`);
  return v;
};
const text = (v, what) => {
  if (v == null) return '';
  if (typeof v !== 'string' || /[\n\r]/.test(v)) fail(`${what} must be a one-line string`);
  return v;
};

// validate the parsed file; returns { shared, apps } with every field filled in
export function readApps(doc) {
  if (!doc || typeof doc !== 'object' || Array.isArray(doc)) fail('expected the keys "apps" (and optionally "shared")');
  for (const k of Object.keys(doc)) if (!['apps', 'shared'].includes(k)) fail(`unknown key "${k}" (known: apps, shared)`);
  if (!Array.isArray(doc.apps) || !doc.apps.length) fail('"apps" must be a list with at least one app');
  const seen = new Set();
  const apps = doc.apps.map((a, i) => {
    if (!a || typeof a !== 'object' || Array.isArray(a)) fail(`app ${i + 1} must be a map of fields`);
    for (const k of Object.keys(a)) if (!APP_KEYS.includes(k)) fail(`app ${a.name || i + 1}: unknown field "${k}" (known: ${APP_KEYS.join(', ')})`);
    const name = a.name;
    if (typeof name !== 'string' || !NAME.test(name)) fail(`app ${i + 1}: name "${name}" must be lowercase letters, digits and dashes, starting with a letter, at most 30 characters`);
    if (seen.has(name)) fail(`app name "${name}" appears twice`);
    seen.add(name);
    const dir = cleanPath(a.dir, `${name}: dir`);
    const port = a.port == null ? '' : a.port;
    if (port !== '' && !(Number.isInteger(port) && port > 0 && port < 65536)) fail(`${name}: port must be a number from 1 to 65535`);
    const health = text(a.health, `${name}: health`);
    if (health && !/^\/[A-Za-z0-9._~\/-]*$/.test(health)) fail(`${name}: health must be a path like /health`);
    const kind = text(a.kind, `${name}: kind`);
    if (kind && !['container', 'site', 'source'].includes(kind)) fail(`${name}: kind must be container, site or source`);
    const target = text(a.target, `${name}: target`);
    if (target && !/^[A-Za-z0-9._-]+$/.test(target)) fail(`${name}: target must be a Dockerfile stage name`);
    let migrate = '', migrateTarget = '';
    if (typeof a.migrate === 'string') migrate = text(a.migrate, `${name}: migrate`);
    else if (a.migrate && typeof a.migrate === 'object' && !Array.isArray(a.migrate)) {
      for (const k of Object.keys(a.migrate)) if (!['command', 'target'].includes(k)) fail(`${name}: migrate has an unknown field "${k}" (known: command, target)`);
      migrate = text(a.migrate.command, `${name}: migrate.command`);
      if (!migrate) fail(`${name}: migrate needs a command`);
      migrateTarget = text(a.migrate.target, `${name}: migrate.target`);
      if (migrateTarget && !/^[A-Za-z0-9._-]+$/.test(migrateTarget)) fail(`${name}: migrate.target must be a Dockerfile stage name`);
    } else if (a.migrate != null) fail(`${name}: migrate must be a command, or a map with command and target`);
    return {
      name, dir,
      dockerfile: a.dockerfile == null ? (dir === '.' ? 'Dockerfile' : `${dir}/Dockerfile`) : cleanPath(a.dockerfile, `${name}: dockerfile`),
      context: a.context == null ? dir : cleanPath(a.context, `${name}: context`),
      target, port: String(port), health, kind,
      migrate, migrate_target: migrateTarget,
      seed: text(a.seed, `${name}: seed`),
      ci: text(a.ci, `${name}: ci`),
      shared: list(a.shared, `${name}: shared`),
    };
  });
  return { shared: list(doc.shared, 'shared'), apps };
}

// one path segment against one glob segment: * any run of characters, ? one character (no RegExp)
function segment(pat, name) {
  let p = 0, n = 0, star = -1, back = 0;
  while (n < name.length) {
    if (p < pat.length && (pat[p] === '?' || pat[p] === name[n])) { p++; n++; }
    else if (p < pat.length && pat[p] === '*') { star = p++; back = n; }
    else if (star >= 0) { p = star + 1; n = ++back; }
    else return false;
  }
  while (pat[p] === '*') p++;
  return p === pat.length;
}

// segments of the pattern against segments of the path; ** is any number of folders.
// When the pattern runs out first, the rest is below a matched folder: a folder name matches everything below it.
function walk(pat, path, i = 0, j = 0) {
  if (i === pat.length) return true;
  if (pat[i] === '**') {
    for (let k = j; k <= path.length; k++) if (walk(pat, path, i + 1, k)) return true;
    return false;
  }
  return j < path.length && segment(pat[i], path[j]) && walk(pat, path, i + 1, j + 1);
}

// a glob: ** any path, * any name part, ? one character. Returns { test(path) }.
export function glob(pattern) {
  const pat = pattern.replace(/^\.\//, '').split('/').filter(Boolean);
  return { test: (file) => walk(pat, String(file).replace(/^\.\//, '').split('/').filter(Boolean)) };
}

// does this changed path rebuild this app?
export function touches(app, file, shared = []) {
  if (file === 'apps.yml' || file.startsWith('.github/')) return true; // the pipeline itself changed: everything
  if (shared.some((g) => glob(g).test(file))) return true;
  if (app.dir === '.' || file.startsWith(`${app.dir}/`) || file === app.dockerfile) return true;
  return app.shared.some((g) => glob(g).test(file));
}

// the last release tag of an app: release-<app>-<n> with the highest n
export function lastTag(app, tags) {
  const prefix = `release-${app}-`;
  return tags
    .filter((t) => t.startsWith(prefix) && /^\d+$/.test(t.slice(prefix.length)))
    .sort((a, b) => Number(b.slice(prefix.length)) - Number(a.slice(prefix.length)))[0] || '';
}

// the matrix entries: every app, with `changed`, filtered by `only` ('' = the changed ones)
export function select(cfg, { only = '', changed = null, changedSince = null } = {}) {
  const names = cfg.apps.map((a) => a.name);
  let want = names;
  if (only && only !== 'all') {
    want = only.split(',').map((s) => s.trim()).filter(Boolean);
    const unknown = want.filter((n) => !names.includes(n));
    if (unknown.length) fail(`no app named ${unknown.join(', ')} (apps: ${names.join(', ')})`);
  }
  return cfg.apps.filter((a) => want.includes(a.name)).map((a) => {
    const files = changedSince ? changedSince(a) : changed;
    const isChanged = files == null ? true : files.some((f) => touches(a, f, cfg.shared));
    const { shared, ...entry } = a;
    return { ...entry, changed: isChanged };
  }).filter((a) => only || a.changed);
}

// without apps.yml: the one app of APP_DIR, every field empty so the workflows fall back to their variables
export function single(appDir) {
  return [{ name: '', dir: appDir || '.', dockerfile: '', context: '', target: '', port: '', health: '', kind: '', migrate: '', migrate_target: '', seed: '', ci: '', changed: true }];
}

function main() {
  const [cmd, arg] = process.argv.slice(2);
  const file = process.env.APPS_FILE || 'apps.yml';
  const output = (k, v) => { if (process.env.GITHUB_OUTPUT) appendFileSync(process.env.GITHUB_OUTPUT, `${k}=${v}\n`); };
  if (!existsSync(file)) {
    if (cmd === 'get') { console.log(''); return; }
    const l = single(process.env.APP_DIR);
    output('list', JSON.stringify(l)); output('names', ''); output('multi', 'false'); output('any', 'true');
    console.log(`No ${file}: one app in '${l[0].dir}'.`);
    return;
  }
  const cfg = readApps(parseYaml(readFileSync(file, 'utf8')));
  if (cmd === 'get') {
    const a = select(cfg, { only: arg || fail('usage: apps.mjs get <name>') })[0];
    console.log(JSON.stringify(a));
    return;
  }
  if (cmd !== 'matrix') fail('usage: apps.mjs matrix | get <name>');
  let changed = null, changedSince = null;
  if (process.env.CHANGED_FILES) changed = readFileSync(process.env.CHANGED_FILES, 'utf8').split('\n').map((s) => s.trim()).filter(Boolean);
  if (process.env.SINCE_TAGS === '1') {
    const git = (...a) => execFileSync('git', a, { encoding: 'utf8' });
    const tags = git('tag', '-l', 'release-*').split('\n').filter(Boolean);
    changedSince = (a) => {
      const t = lastTag(a.name, tags);
      return t ? git('diff', '--name-only', t, 'HEAD').split('\n').filter(Boolean) : null;
    };
  }
  const l = select(cfg, { only: process.env.ONLY || '', changed, changedSince });
  output('list', JSON.stringify(l)); output('names', l.map((a) => a.name).join(',')); output('multi', 'true'); output('any', l.length ? 'true' : 'false');
  console.log(l.length ? `Apps: ${l.map((a) => a.name).join(', ')}` : 'No app changed.');
  console.log(JSON.stringify(l, null, 2));
}

if (import.meta.url === `file://${process.argv[1]}`) {
  try { main(); } catch (e) { console.error(`::error::${e.message}`); process.exit(1); }
}
