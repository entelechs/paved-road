// Monthly evidence report: what went live, who approved it, whether the checks held, and what went wrong.
// Built only from what GitHub already records (release tags, pull requests, reviews, workflow runs, issues), so it
// takes no extra work and cannot be filled in after the fact.
//
//   GITHUB_TOKEN=... GITHUB_REPOSITORY=org/app MONTH=2026-11 node .github/report/report.mjs > report.md
// MONTH defaults to the previous calendar month.
import { execFileSync } from 'node:child_process';

// ---------- pure helpers (tested in report.test.mjs) ----------
export function monthRange(month, now = new Date()) {
  let y, m;
  if (month) [y, m] = month.split('-').map(Number);
  else { const d = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - 1, 1)); y = d.getUTCFullYear(); m = d.getUTCMonth() + 1; }
  if (!y || !m || m < 1 || m > 12) throw new Error(`MONTH must look like 2026-11, got ${month}`);
  const start = new Date(Date.UTC(y, m - 1, 1));
  const end = new Date(Date.UTC(y, m, 1));
  const label = `${y}-${String(m).padStart(2, '0')}`;
  const last = new Date(end - 86400000).toISOString().slice(0, 10);
  return { start, end, label, first: start.toISOString().slice(0, 10), last };
}

// "Released by alice: fix prices\nImage: ...\nChanges since: release-6\nRun: https://..."
export function parseRelease(message) {
  const PATTERNS = { Image: /^Image:\s*(.*)$/m, 'Changes since': /^Changes since:\s*(.*)$/m, Run: /^Run:\s*(.*)$/m };
  const line = (k) => (message.match(PATTERNS[k]) || [])[1]?.trim() || '';
  const by = message.match(/^Released by ([^:\n]+):?\s*(.*)$/m);
  return { by: by?.[1]?.trim() || '', reason: by?.[2]?.trim() || '', image: line('Image'), since: line('Changes since'), run: line('Run') };
}

// Several apps (apps.yml) tag each app on its own: release-<app>-<n>. The app of a tag, or '' for release-<n>.
export function appOf(tag) {
  return tag.match(/^release-([a-z][a-z0-9-]*)-\d+$/)?.[1] || '';
}

// releases per app, e.g. "shop 2, fleet 1"; empty when the repository has one app
export function perApp(releases) {
  const n = {};
  for (const r of releases) { const a = appOf(r.tag); if (a) n[a] = (n[a] || 0) + 1; }
  return Object.entries(n).map(([a, c]) => `${a} ${c}`).join(', ');
}

// AI agents with their own GitHub App, by login. Extend with the variable AI_AGENT_LOGINS (comma-separated).
export const AI_AGENTS = {
  'claude[bot]': 'Claude', 'copilot': 'Copilot', 'copilot-swe-agent[bot]': 'Copilot',
  'chatgpt-codex-connector[bot]': 'Codex', 'google-labs-jules[bot]': 'Jules', 'gemini-code-assist[bot]': 'Gemini',
  'devin-ai-integration[bot]': 'Devin', 'cursor[bot]': 'Cursor', 'amazon-q-developer[bot]': 'Amazon Q',
};
export function aiAgent(login, extra = '') {
  const l = String(login ?? '').toLowerCase();
  if (AI_AGENTS[l]) return AI_AGENTS[l];
  const more = String(extra).split(',').map((s) => s.trim().toLowerCase()).filter(Boolean);
  return more.includes(l) ? login : '';
}
const isBot = (login, type) => type === 'Bot' || /\[bot\]$/i.test(String(login ?? ''));

// a pull request meets the four-eyes rule when a PERSON other than the author approved it: approvals by bots and AI
// agents do not count, so a change an AI agent wrote always needs a human approval
export function fourEyes(author, reviews) {
  const latest = new Map();
  for (const r of reviews) if (r.user?.login && r.state !== 'COMMENTED') latest.set(r.user.login, { state: r.state, type: r.user.type });
  const approvers = [...latest]
    .filter(([who, v]) => v.state === 'APPROVED' && who !== author && !isBot(who, v.type) && !aiAgent(who))
    .map(([who]) => who);
  return { ok: approvers.length > 0, approvers };
}

export const inRange = (iso, { start, end }) => { const t = Date.parse(iso); return t >= start && t < end; };

export function table(head, rows) {
  if (!rows.length) return '_None._\n';
  const cell = (c) => String(c ?? '').replace(/\|/g, '\\|').replace(/\n/g, ' ');
  return [`| ${head.join(' | ')} |`, `|${head.map(() => '---').join('|')}|`, ...rows.map((r) => `| ${r.map(cell).join(' | ')} |`)].join('\n') + '\n';
}

// ---------- GitHub ----------
const API = process.env.GITHUB_API_URL || 'https://api.github.com';
async function gh(path, { optional = false } = {}) {
  const r = await fetch(`${API}${path}`, {
    headers: { authorization: `Bearer ${process.env.GITHUB_TOKEN}`, accept: 'application/vnd.github+json', 'x-github-api-version': '2022-11-28' },
  });
  if (!r.ok) { if (optional) return null; throw new Error(`${r.status} ${path}: ${await r.text()}`); }
  return r.json();
}
async function pages(path, key, max = 10) {
  const out = [];
  for (let p = 1; p <= max; p++) {
    const sep = path.includes('?') ? '&' : '?';
    const j = await gh(`${path}${sep}per_page=100&page=${p}`, { optional: true });
    if (!j) return out.length ? out : null;
    const items = key ? j[key] : j;
    out.push(...items);
    if (items.length < 100) break;
  }
  return out;
}

async function main() {
  const repo = process.env.GITHUB_REPOSITORY;
  const range = monthRange(process.env.MONTH);
  const dates = `${range.first}..${range.last}`;

  // releases: the protected release-N tags, straight from git
  const raw = execFileSync('git', ['for-each-ref', 'refs/tags/release-*', '--format=%(refname:short)%00%(creatordate:iso-strict)%00%(contents)%01'], { encoding: 'utf8' });
  const releases = raw.split('\x01').map((s) => s.trim()).filter(Boolean).map((s) => {
    const [tag, date, msg] = s.split('\0');
    return { tag, date, ...parseRelease(msg || '') };
  }).filter((r) => inRange(r.date, range)).sort((a, b) => a.date.localeCompare(b.date));

  // who approved each release in the production environment (the release workflow's gate)
  for (const r of releases) {
    const id = r.run.match(/\/runs\/(\d+)/)?.[1];
    const approvals = id ? (await gh(`/repos/${repo}/actions/runs/${id}/approvals`, { optional: true })) || [] : [];
    r.approvedBy = approvals.filter((a) => a.state === 'approved').map((a) => a.user.login).join(', ');
  }

  const runs = async (file) => (await pages(`/repos/${repo}/actions/workflows/${file}/runs?created=${dates}`, 'workflow_runs')) || [];
  const [rollbacks, security, ci] = await Promise.all([runs('rollback.yml'), runs('security.yml'), runs('ci.yml')]);

  // merged pull requests and their reviews
  const merged = (await pages(`/search/issues?q=${encodeURIComponent(`repo:${repo} is:pr is:merged merged:${dates}`)}`, 'items', 3)) || [];
  const prs = [];
  for (const pr of merged) {
    const reviews = (await pages(`/repos/${repo}/pulls/${pr.number}/reviews`)) || [];
    prs.push({ number: pr.number, title: pr.title, author: pr.user.login, agent: aiAgent(pr.user.login, process.env.AI_AGENT_LOGINS), ...fourEyes(pr.user.login, reviews) });
  }

  const issues = async (label) => (await pages(`/repos/${repo}/issues?labels=${label}&state=all&since=${range.start.toISOString()}`)) || [];
  const [incidents, drills, drift] = await Promise.all([issues('incident'), issues('restore-drill'), issues('drift')]);
  const opened = (list) => list.filter((i) => !i.pull_request && inRange(i.created_at, range));
  const dependabot = await pages(`/repos/${repo}/dependabot/alerts?state=open`);

  const stat = (list) => {
    const done = list.filter((r) => r.status === 'completed');
    const ok = done.filter((r) => r.conclusion === 'success').length;
    return `${done.length} runs, ${ok} passed${done.length ? ` (${Math.round((100 * ok) / done.length)}%)` : ''}`;
  };
  const without = prs.filter((p) => !p.ok);
  const byAgent = prs.filter((p) => p.agent).reduce((m, p) => ({ ...m, [p.agent]: (m[p.agent] || 0) + 1 }), {});

  const md = [];
  md.push(`# Evidence report ${range.label} · ${repo}`, '');
  md.push(`Generated ${new Date().toISOString().slice(0, 16).replace('T', ' ')} UTC from GitHub's own records; runs link to their details.`, '');
  md.push('## In short', '');
  md.push(`- **${releases.length}** release(s) to production${perApp(releases) ? ` (${perApp(releases)})` : ''}, **${rollbacks.filter((r) => r.conclusion === 'success').length}** rollback(s).`);
  md.push(`- **${prs.length}** change(s) merged; **${prs.length - without.length}** approved by someone other than the author${without.length ? `, **${without.length} not** (see below)` : ''}.`);
  md.push(`- Opened by an AI agent: **${Object.values(byAgent).reduce((a, b) => a + b, 0)}**${Object.keys(byAgent).length ? ` (${Object.entries(byAgent).map(([a, n]) => `${a} ${n}`).join(', ')})` : ''}; each needs a person's approval, AI approvals do not count.`);
  md.push(`- Build and test checks: ${stat(ci)}. Security scans: ${stat(security)}.`);
  md.push(`- Open known vulnerabilities (Dependabot): ${dependabot ? dependabot.length : 'not readable with this token'}.`);
  md.push(`- Incidents: ${opened(incidents).length}. Infrastructure drift reports: ${opened(drift).length}. Restore drills closed: ${drills.filter((i) => i.closed_at && inRange(i.closed_at, range)).length}.`, '');
  md.push('## Releases', '', table(['Tag', 'When (UTC)', 'Released by', 'Environment reviewers', 'Reason', 'Changes since', 'Run'],
    releases.map((r) => [r.tag, r.date.slice(0, 16).replace('T', ' '), r.by, r.approvedBy || '–', r.reason, r.since, r.run ? `[run](${r.run})` : ''])));
  md.push('## Rollbacks', '', table(['When (UTC)', 'By', 'Result', 'Run'],
    rollbacks.map((r) => [r.created_at.slice(0, 16).replace('T', ' '), r.triggering_actor?.login || r.actor?.login, r.conclusion || r.status, `[run](${r.html_url})`])));
  md.push('## Changes merged', '', table(['PR', 'Title', 'Author', 'AI agent', 'Approved by (people)', 'Four eyes'],
    prs.map((p) => [`#${p.number}`, p.title, p.author, p.agent || '–', p.approvers.join(', '), p.ok ? 'yes' : '**no**'])));
  md.push('## Incidents', '', table(['Issue', 'Title', 'Opened', 'Closed'],
    opened(incidents).map((i) => [`#${i.number}`, i.title, i.created_at.slice(0, 10), i.closed_at?.slice(0, 10) || 'open'])));
  md.push('## How to read this', '');
  md.push('- *Released by* is the release approval: the gate only lets someone in `RELEASE_APPROVERS` release, and only if they wrote none of the changes going live (unless `FOUR_EYES=false`). *Environment reviewers* lists extra approvals, if the production environment requires them.');
  md.push('- *Four eyes = no* means a change reached main without an approval from someone else. The rules forbid it, so it points at an admin bypass: ask why.');
  md.push('- A release without a run link was not made by the pipeline.');
  md.push('- Rollbacks are normal; several in one month point at changes that need more testing before release.');
  process.stdout.write(md.join('\n') + '\n');
}

if (import.meta.url === `file://${process.argv[1]}`) main().catch((e) => { console.error(e); process.exit(1); });
