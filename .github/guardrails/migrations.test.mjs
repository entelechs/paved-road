import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findings, MIGRATION_PATH, rollbackMask } from './migrations.mjs';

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

test('making a column optional is an expand step', () => {
  assert.deepEqual(findings('migrations/9.sql', ['ALTER TABLE orders ALTER COLUMN price DROP NOT NULL;']), []);
  assert.equal(findings('migrations/9.sql', ['ALTER TABLE orders ALTER COLUMN price SET NOT NULL;']).length, 1);
  assert.equal(findings('migrations/9.sql', ['ALTER TABLE orders ALTER COLUMN price int NOT NULL;']).length, 1);
});

test('rollback methods and sections are skipped, per tool', () => {
  const ef = [
    'public partial class AddPriceCents : Migration {',
    '  protected override void Up(MigrationBuilder migrationBuilder) {',
    '    migrationBuilder.AddColumn<int>(name: "PriceCents", table: "Orders", nullable: true);',
    '  }',
    '  protected override void Down(MigrationBuilder migrationBuilder) {',
    '    migrationBuilder.DropColumn(name: "PriceCents", table: "Orders");',
    '  }',
    '}',
  ];
  const mask = rollbackMask(ef.join('\n'));
  const forward = ef.filter((_, i) => !mask[i]);
  assert.deepEqual(findings('Migrations/1_AddPriceCents.cs', forward), []);
  assert.equal(mask[5], true);

  const alembic = ['def upgrade():', "    op.add_column('orders', sa.Column('x'))", 'def downgrade():', "    op.drop_column('orders', 'x')"];
  assert.deepEqual(rollbackMask(alembic.join('\n')), [false, false, true, true]);
  const goose = ['-- +goose Up', 'ALTER TABLE o ADD COLUMN x int;', '-- +goose Down', 'ALTER TABLE o DROP COLUMN x;'];
  assert.deepEqual(rollbackMask(goose.join('\n')), [false, false, true, true]);
  const rails = ['def up', '  add_column :o, :x, :integer', 'end', 'def down', '  remove_column :o, :x', 'end'];
  assert.deepEqual(rollbackMask(rails.join('\n')).slice(3), [true, true, true]);
});
