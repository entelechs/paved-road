import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findings, MIGRATION_PATH } from './migrations.mjs';

test('only migration files count', () => {
  assert.equal(MIGRATION_PATH.test('db/migrations/0003_add.sql'), true);
  assert.equal(MIGRATION_PATH.test('src/Data/Migrations/2026_AddPrice.cs'), true);
  assert.equal(MIGRATION_PATH.test('src/app/orders.ts'), false);
  assert.deepEqual(findings('src/orders.ts', ['DROP TABLE orders']), []);
});

test('expand steps pass', () => {
  const ok = ['ALTER TABLE orders ADD COLUMN price_cents integer NULL;', 'CREATE INDEX ix ON orders(price_cents);',
    'migrationBuilder.AddColumn<int>(name: "PriceCents", table: "Orders", nullable: true);'];
  assert.deepEqual(findings('migrations/0004.sql', ok), []);
});

test('contract steps are found, per framework', () => {
  const cases = [
    ['migrations/1.sql', 'ALTER TABLE orders DROP COLUMN price;'],
    ['migrations/2.sql', 'ALTER TABLE orders RENAME COLUMN price TO price_eur;'],
    ['migrations/3.sql', 'ALTER TABLE orders ALTER COLUMN price TYPE numeric(12,2);'],
    ['Migrations/4.cs', 'migrationBuilder.DropColumn(name: "Price", table: "Orders");'],
    ['app/migrations/0005.py', "migrations.RemoveField(model_name='order', name='price'),"],
    ['db/migrate/6.rb', 'remove_column :orders, :price'],
    ['alembic/versions/7.py', "op.drop_column('orders', 'price')"],
  ];
  for (const [p, l] of cases) assert.equal(findings(p, [l]).length, 1, `${p}: ${l}`);
});

test('comments do not count', () => {
  assert.deepEqual(findings('migrations/8.sql', ['-- DROP COLUMN price later, in the contract step']), []);
});
