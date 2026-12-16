// Database change guard. During a release and a rollback the PREVIOUS version of the app keeps running against the
// same database, so a migration may only ADD (expand). Removing or renaming (contract) is allowed only in a later
// pull request, once no running version uses the old shape, and only with the label `db-contract`.
//
//   BASE_REF=main LABELS='["db-contract"]' node .github/guardrails/migrations.mjs
import { execFileSync } from 'node:child_process';
import { appendFileSync, readFileSync } from 'node:fs';

export const MIGRATION_PATH = /(^|\/)(migrations?|Migrations|db\/migrate|alembic\/versions|flyway|liquibase|sql)\/|\.sql$/;

export const DESTRUCTIVE = [
  [/\bDROP\s+(TABLE|COLUMN|INDEX|VIEW|SCHEMA)\b/i, 'drops something'],
  [/\bRENAME\s+(COLUMN|TO)\b|\bsp_rename\b/i, 'renames something'],
  // making a column required or changing its type; DROP NOT NULL (making it optional) is an expand step and passes
  [/\bSET\s+NOT\s+NULL\b|\bALTER\s+COLUMN\s+\S+\s+(SET\s+DATA\s+)?TYPE\b|\bALTER\s+COLUMN\s+\S+\s+(?!DROP\b|SET\b)\w+(\([^)]*\))?\s+NOT\s+NULL\b/i, 'changes a column type or makes it required'],
  [/\bTRUNCATE\b/i, 'empties a table'],
  [/\.(DropTable|DropColumn|DropIndex|RenameTable|RenameColumn|AlterColumn)\s*\(/, 'EF Core: drops, renames or alters'],
  [/\b(RemoveField|DeleteModel|RenameField|RenameModel|AlterField)\s*\(/, 'Django: removes, renames or alters'],
  [/\b(remove_column|rename_column|drop_table|change_column|remove_reference)\b/, 'Rails: removes, renames or changes'],
  [/\bop\.(drop_table|drop_column|alter_column)\s*\(/, 'Alembic: drops or alters'],
];

// Migration tools put the rollback next to the change: EF Core Down(), Alembic downgrade(), Rails `def down`, and
// SQL sections like `-- +goose Down` or `-- migrate:down`. A rollback of an expand step drops what Up() adds, so those
// lines are not checked. Returns, per line of the file, whether it belongs to a rollback.
const DOWN_START = /\bvoid\s+Down\s*\(|^\s*def\s+downgrade\s*\(|^\s*def\s+down\b|^\s*--\s*(\+goose\s+Down|migrate:down|\+migrate\s+Down)\b/i;
const UP_START = /\bvoid\s+Up\s*\(|^\s*def\s+upgrade\s*\(|^\s*def\s+(up|change)\b|^\s*--\s*(\+goose\s+Up|migrate:up|\+migrate\s+Up)\b|\bvoid\s+BuildTargetModel\s*\(/i;
export function rollbackMask(text) {
  let down = false;
  return text.split('\n').map((line) => {
    if (UP_START.test(line)) down = false;
    else if (DOWN_START.test(line)) down = true;
    return down;
  });
}

export function findings(path, addedLines) {
  if (!MIGRATION_PATH.test(path)) return [];
  const out = [];
  addedLines.forEach((line) => {
    const code = line.replace(/--.*$|\/\/.*$|#.*$/, '');
    for (const [re, what] of DESTRUCTIVE) if (re.test(code)) { out.push({ path, line: line.trim(), what }); break; }
  });
  return out;
}

function main() {
  const base = process.env.BASE_REF;
  if (!base) { console.log('Not a pull request: nothing to check.'); return; }
  const labels = JSON.parse(process.env.LABELS || '[]');
  const git = (...a) => execFileSync('git', a, { encoding: 'utf8', maxBuffer: 64 << 20 });
  const mb = git('merge-base', 'HEAD', `origin/${base}`).trim();
  const files = git('diff', '--name-only', '--diff-filter=AM', mb, 'HEAD').split('\n').filter(Boolean);
  const all = files.flatMap((f) => {
    // line numbers of the added lines, from the hunk headers (@@ -a,b +c,d @@), so rollback sections can be skipped
    const mask = rollbackMask(readFileSync(f, 'utf8'));
    const lines = [];
    let at = 0;
    for (const l of git('diff', '-U0', mb, 'HEAD', '--', f).split('\n')) {
      const h = l.match(/^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/);
      if (h) { at = Number(h[1]); continue; }
      if (l.startsWith('+') && !l.startsWith('+++')) { if (!mask[at - 1]) lines.push(l.slice(1)); at++; }
    }
    return findings(f, lines);
  });
  if (!all.length) { console.log('No destructive database changes.'); return; }
  const table = ['| File | Change | Line |', '|---|---|---|', ...all.map((f) => `| \`${f.path}\` | ${f.what} | \`${f.line.slice(0, 100)}\` |`)].join('\n');
  console.log(table);
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `## Destructive database changes\n\n${table}\n`);
  if (labels.includes('db-contract')) {
    console.log('Label db-contract is set: allowed. The reviewer confirms that no running version (live or the previous one) still uses what is removed.');
    return;
  }
  console.log('::error::This pull request removes, renames or narrows something in the database. The previous version keeps running during a release and a rollback, and would break. Split it: first a pull request that only adds (expand) and is released, then this change in a later pull request with the label db-contract. See docs/course/09-database-changes.md.');
  process.exit(1);
}

if (import.meta.url === `file://${process.argv[1]}`) main();
