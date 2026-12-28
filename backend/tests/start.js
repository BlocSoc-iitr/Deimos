import { readFileSync } from 'node:fs';

const { TEST_DATABASE_URL, TEST_SCHEMA = 'test_backend', PORT = '0' } = process.env;
if (!TEST_DATABASE_URL) throw new Error('Set TEST_DATABASE_URL, such as postgres://user:password@localhost:5432/name');

// The backend takes a setting that is missing here from .env, which can name the team's database.
const { hostname, port, username, password, pathname } = new URL(TEST_DATABASE_URL);
Object.assign(process.env, {
  PORT,
  DB_HOST: hostname,
  DB_PORT: port,
  DB_NAME: pathname.slice(1),
  DB_USER: decodeURIComponent(username),
  DB_PASSWORD: decodeURIComponent(password),
  PGOPTIONS: `-c search_path=${TEST_SCHEMA}`,
});

const { query, pool } = await import('../config/database.js');
await query(`DROP SCHEMA IF EXISTS ${TEST_SCHEMA} CASCADE; CREATE SCHEMA ${TEST_SCHEMA}`);
await query(readFileSync(new URL('../db/schema.sql', import.meta.url), 'utf8'));
export const { server } = await import('../server.js');
export const clear = () => query(`DELETE FROM ${TEST_SCHEMA}.benchmarks`);
export const stop = () => {
  server.close();
  return pool.end();
};
