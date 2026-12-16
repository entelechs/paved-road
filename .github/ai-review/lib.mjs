// Pure logic of the reviewer: no network, no GitHub, no model. Unit-tested in lib.test.mjs.

/** Files a reviewer should not spend tokens on. */
export const SKIP = [
  /(^|\/)package-lock\.json$/, /(^|\/)pnpm-lock\.yaml$/, /(^|\/)yarn\.lock$/, /(^|\/)bun\.lockb?$/,
  /(^|\/)(dist|build|out|\.next|\.open-next|coverage|node_modules)\//,
  /\.min\.(js|css)$/, /\.(png|jpe?g|gif|webp|avif|ico|pdf|zip|woff2?|ttf|mp4|mov)$/i,
  /(^|\/)drizzle\/meta\//, /\.snap$/,
];
export const skipFile = (path) => SKIP.some((re) => re.test(path));

/**
 * "provider:model" → { provider, model }. The provider is everything before the FIRST colon, so model ids that contain
 * colons themselves (e.g. "compatible:llama3.1:70b" for Ollama) keep working.
 */
export function parseModelSpec(spec) {
  const s = String(spec ?? '').trim();
  const i = s.indexOf(':');
  if (i <= 0 || i === s.length - 1) throw new Error(`Model "${s}" must look like provider:model, e.g. anthropic:claude-opus-5-5`);
  return { provider: s.slice(0, i).toLowerCase(), model: s.slice(i + 1), id: s };
}

/** The AI_REVIEW_MODELS variable: one model per line or comma-separated; # starts a comment. */
export function parseModelList(text) {
  return String(text ?? '')
    .split(/[\n,]/).map((l) => l.replace(/#.*/, '').trim()).filter(Boolean)
    .map(parseModelSpec);
}

/**
 * A unified diff → per file: the new-side line numbers that are part of the diff (where GitHub accepts an inline
 * comment) and an annotated text for the model, with new-side line numbers so it can cite lines exactly.
 */
export function parseDiff(diff) {
  const files = [];
  let f = null, newLine = 0;
  for (const raw of String(diff).split('\n')) {
    if (raw.startsWith('diff --git ')) {
      f = { path: null, commentable: new Set(), lines: [], deleted: false };
      files.push(f);
      continue;
    }
    if (!f) continue;
    if (raw.startsWith('+++ ')) { const p = raw.slice(4).trim(); f.path = p === '/dev/null' ? null : p.replace(/^b\//, ''); continue; }
    if (raw.startsWith('--- ')) { if (raw.slice(4).trim() === '/dev/null') f.added = true; continue; }
    if (raw.startsWith('deleted file')) { f.deleted = true; continue; }
    const h = raw.match(/^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@(.*)$/);
    if (h) { newLine = Number(h[1]); f.lines.push(`@@ ${h[2].trim()}`.trimEnd()); continue; }
    if (raw.startsWith('\\')) continue; // "\ No newline at end of file"
    if (raw.startsWith('+')) { f.commentable.add(newLine); f.lines.push(`${String(newLine).padStart(5)} + ${raw.slice(1)}`); newLine++; }
    else if (raw.startsWith('-')) { f.lines.push(`      - ${raw.slice(1)}`); }
    else if (raw.startsWith(' ')) { f.commentable.add(newLine); f.lines.push(`${String(newLine).padStart(5)}   ${raw.slice(1)}`); newLine++; }
  }
  return files.filter((x) => x.path && !x.deleted);
}

/** Annotated diff for the prompt, skipping noise and cutting at a character budget (whole files only). */
export function renderDiff(files, maxChars = 120_000) {
  const out = [], skipped = [], cut = [];
  let used = 0;
  for (const f of files) {
    if (skipFile(f.path)) { skipped.push(f.path); continue; }
    const block = `### ${f.path}\n${f.lines.join('\n')}\n`;
    if (used + block.length > maxChars) { cut.push(f.path); continue; }
    out.push(block); used += block.length;
  }
  return { text: out.join('\n'), skipped, cut };
}

/** GitHub's pulls.listFiles entries (with .patch) → Map(path → Set of commentable new-side lines). */
export function commentableFromPatches(prFiles) {
  const m = new Map();
  for (const pf of prFiles) {
    if (!pf.patch || pf.status === 'removed') continue;
    const [parsed] = parseDiff(`diff --git a/${pf.filename} b/${pf.filename}\n--- a/${pf.filename}\n+++ b/${pf.filename}\n${pf.patch}`);
    if (parsed) m.set(pf.filename, parsed.commentable);
  }
  return m;
}

export const SEVERITY_RANK = { blocker: 3, major: 2, minor: 1 };
export const SEVERITY_ICON = { blocker: '🔴', major: '🟠', minor: '🟡' };

/**
 * Findings from several models → clusters. Two findings are "the same" when they point at the same file within
 * `near` lines of each other. Each cluster knows which models raised it: agreement between independent models is
 * the most useful signal a multi-model review gives.
 */
export function cluster(results, near = 3) {
  const all = [];
  for (const r of results) for (const f of r.findings ?? []) all.push({ ...f, model: r.model });
  all.sort((a, b) => a.path.localeCompare(b.path) || a.line - b.line || SEVERITY_RANK[b.severity] - SEVERITY_RANK[a.severity]);
  const clusters = [];
  for (const f of all) {
    const c = clusters.find((k) => k.path === f.path && Math.abs(k.line - f.line) <= near);
    if (c) {
      c.items.push(f);
      if (!c.models.includes(f.model)) c.models.push(f.model);
      if (SEVERITY_RANK[f.severity] > SEVERITY_RANK[c.severity]) { c.severity = f.severity; c.line = f.line; }
    } else {
      clusters.push({ path: f.path, line: f.line, severity: f.severity, models: [f.model], items: [f] });
    }
  }
  return clusters.sort((a, b) =>
    SEVERITY_RANK[b.severity] - SEVERITY_RANK[a.severity] || b.models.length - a.models.length || a.path.localeCompare(b.path));
}

/** Snap a line to the nearest commentable line in the diff (models are sometimes off by one or two). */
export function snapLine(commentable, line, maxDistance = 3) {
  if (!commentable || commentable.size === 0) return null;
  if (commentable.has(line)) return line;
  for (let d = 1; d <= maxDistance; d++) {
    if (commentable.has(line - d)) return line - d;
    if (commentable.has(line + d)) return line + d;
  }
  return null;
}

/** Markdown body of one inline comment for a cluster. */
export function clusterBody(c, totalModels) {
  const lead = c.items.find((i) => i.severity === c.severity) ?? c.items[0];
  const agree = totalModels > 1
    ? `\n\n<sub>${c.models.length}/${totalModels} models: ${c.models.map((m) => `\`${m}\``).join(', ')}${c.models.length > 1 ? ' — independent agreement' : ''}</sub>`
    : '';
  const others = c.items.filter((i) => i !== lead).map((i) => `- \`${i.model}\`: ${i.title}`).join('\n');
  const suggestion = lead.suggestion ? `\n\n\`\`\`suggestion\n${lead.suggestion.replace(/\n$/, '')}\n\`\`\`` : '';
  return `${SEVERITY_ICON[c.severity]} **${lead.title}**\n\n${lead.detail}${suggestion}${others ? `\n\n<details><summary>Also noted here</summary>\n\n${others}\n</details>` : ''}${agree}`;
}

/** Should the check fail? policy: "none" (advisory, default) or "blocker". minAgree: how many models must agree. */
export function shouldFail(clusters, policy = 'none', minAgree = 1) {
  if (policy !== 'blocker') return false;
  // count only the models that themselves called it a blocker, not models that merely noticed the same lines
  return clusters.some((c) => new Set(c.items.filter((i) => i.severity === 'blocker').map((i) => i.model)).size >= minAgree);
}
