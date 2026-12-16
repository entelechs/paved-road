// Database change guard. During a release and a rollback the PREVIOUS version of the app keeps running against the
// same database, so a migration may only ADD (expand). Removing or renaming (contract) is allowed only in a later
// pull request, once no running version uses the old shape, and only with the label `db-contract`.
//
//   BASE_REF=main LABELS='["db-contract"]' node .github/guardrails/migrations.mjs
import { execFileSync } from 'node:child_process';
import { appendFileSync } from 'node:fs';

export const MIGRATION_PATH = /(^|\/)(migrations?|Migrations|db\/migrate|alembic\/versions|flyway|liquibase|sql)\/|\.sql$/;

export const DESTRUCTIVE = [
  [/\bDROP\s+(TABLE|COLUMN|INDEX|VIEW|SCHEMA)\b/i, 'drops something'],
  [/\bRENAME\s+(COLUMN|TO)\b|\bsp_rename\b/i, 'renames something'],
  [/\bALTER\s+(TABLE\s+\S+\s+)?ALTER\s+COLUMN\b.*\b(TYPE|NOT\s+NULL)\b|\bALTER\s+COLUMN\s+\S+\s+\S+.*\bNOT\s+NULL\b/i, 'changes a column type or makes it required'],
  [/\bTRUNCATE\b/i, 'empties a table'],
  [/\.(DropTable|DropColumn|DropIndex|RenameTable|RenameColumn|AlterColumn)\s*\(/, 'EF Core: drops, renames or alters'],
  [/\b(RemoveField|DeleteModel|RenameField|RenameModel|AlterField)\s*\(/, 'Django: removes, renames or alters'],
  [/\b(remove_column|rename_column|drop_table|change_column|remove_reference)\b/, 'Rails: removes, renames or changes'],
  [/\bop\.(drop_table|drop_column|alter_column)\s*\(/, 'Alembic: drops or alters'],
];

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
  const all = files.flatMap((f) => findings(f, git('diff', '-U0', mb, 'HEAD', '--', f).split('\n')
    .filter((l) => l.startsWith('+') && !l.startsWith('+++')).map((l) => l.slice(1))));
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
