import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

const { TEST_DATABASE_URL, TEST_SCHEMA = 'test_backend', PORT = '0' } = process.env;
if (!TEST_DATABASE_URL) throw new Error('Set TEST_DATABASE_URL, such as postgres://user:password@localhost:5432/name');

// The backend takes a setting that is missing here from .env, which can name the team's database.
const { host, port, database, user, password } = new pg.Client(TEST_DATABASE_URL);
Object.assign(process.env, {
  PORT,
  DB_HOST: host,
  DB_PORT: port,
  DB_NAME: database,
  DB_USER: user,
  DB_PASSWORD: password,
  PGOPTIONS: `-c search_path=${TEST_SCHEMA}`,
});

const { query, pool } = await import('../config/database.js');
await query(`DROP SCHEMA IF EXISTS ${TEST_SCHEMA} CASCADE; CREATE SCHEMA ${TEST_SCHEMA}`);
execFileSync(process.execPath, [fileURLToPath(new URL('../db/init.js', import.meta.url))]);
export const { server } = await import('../server.js');
export const clear = () => query(`DELETE FROM ${TEST_SCHEMA}.benchmarks`);
export const table = async (columns) =>
  (await query(`SELECT ${columns} FROM ${TEST_SCHEMA}.benchmarks ORDER BY ${columns}`)).rows.map(Object.values);
export const stop = () => {
  server.close();
  return pool.end();
};
