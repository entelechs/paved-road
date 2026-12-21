// The web app's migrate command (apps.yml `migrate`), run once with the `tools` image before a release starts, and
// with --seed in a preview. A real app runs its migration tool here; this example has no database.
const seed = process.argv.includes('--seed');
if (!process.env.DATABASE_URL) console.log('No DATABASE_URL: nothing to migrate.');
else console.log(seed ? 'Migrated and seeded (example).' : 'Migrated (example).');
