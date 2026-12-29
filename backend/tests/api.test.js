import assert from 'node:assert/strict';
import { after, beforeEach, test } from 'node:test';
import { benchmarkVersion, iPhone, result } from './result.js';
import { clear, server, stop, table } from './start.js';

const call = async (path, body) => {
  const response = await fetch(`http://localhost:${server.address().port}/api/${path}`, body && {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
  return { status: response.status, ...(await response.json()) };
};
const assertHas = (actual, expected) => assert.deepEqual(actual, { ...actual, ...expected });
const upload = async (...results) =>
  assertHas(await call('benchmark-results', { results }), { status: 201, success: true, rejected: 0 });
const seconds = ({ data }) => data.map((row) => row.provingTimeMiliSeconds / 1000);

beforeEach(clear);
after(stop);

for (const [path, wrap] of [['benchmark-results', (one) => ({ results: [one] })], ['benchmark-result', (one) => one]]) {
  for (const sent of [result(3), result(0)]) {
    test(`${path} saves a result of ${sent.provingTimeMiliSeconds} ms as the phone sent it`, async () => {
      assertHas(await call(path, wrap(sent)), { status: 201, success: true });
      const { data } = await call('benchmarks');
      assert.equal(data.length, 1);
      assertHas(data[0], sent);
    });
  }
}

test('the same proof sent again is averaged into the saved result', async () => {
  for (const day of [1, 2, 6]) await upload(result(day, { timestamp: `2026-12-0${day}T10:00:00.000Z` }));
  const { data } = await call('benchmarks');
  assert.equal(data.length, 1);
  assertHas(data[0], result(3, { timestamp: '2026-12-06T10:00:00.000Z' }));
});

test('other phones, input sizes, circuits and proof systems keep their own numbers', async () => {
  await upload(
    result(1), result(10, {}, { deviceId: 'pixel-2' }), result(11, { inputSize: 128 }),
    result(12, { circuit: 'mimc256' }), result(13, { language: 'barretenberg' }), result(14, { framework: 'Other' }),
  );
  await upload(result(3));
  assert.deepEqual(seconds(await call('benchmarks')).sort((a, b) => a - b), [2, 10, 11, 12, 13, 14]);
});

test('results of another version are kept, but neither shown nor averaged with those of today', async () => {
  const older = [result(9, { benchmarkVersion: undefined }), result(8, { circuit: 'mimc256', benchmarkVersion: undefined })];
  await upload(...older);
  await upload(result(1), result(7, { benchmarkVersion: benchmarkVersion + 1 }));
  await upload(result(3), older[0]);
  const reply = await call('benchmarks');
  assert.deepEqual(seconds(reply), [2]);
  assert.equal(reply.data[0].benchmarkVersion, benchmarkVersion);
  assert.equal(reply.averages.provingTimeMiliSeconds, 2000);
  assertHas(await call('filters'), { benchmarkVersion, circuits: ['all', 'sha256'] });
  assert.deepEqual(await table('benchmark_version, proving_time_ms, sample_count'), [[0, 8000, 1], [0, 9000, 2], [benchmarkVersion, 2000, 2], [benchmarkVersion + 1, 7000, 1]]);
});

test('filters leave only what matches, and average only that', async () => {
  await upload(
    result(1),
    result(2, { language: 'barretenberg' }, iPhone),
    result(4, { circuit: 'mimc256' }, iPhone),
    result(9, { circuit: 'mimc256', framework: 'Other' }),
  );
  for (const [search, matches, mean] of [
    ['', [1, 2, 4, 9], 4],
    ['circuit=sha256', [1, 2], 1.5],
    ['framework=Other', [9], 9],
    ['language=barretenberg', [2], 2],
    ['platform=iOS', [2, 4], 3],
    ['circuit=mimc256&framework=all&language=circom&platform=iOS', [4], 4],
  ]) {
    const reply = await call(`benchmarks?${search}`);
    assert.deepEqual(seconds(reply).sort(), matches, search);
    assert.equal(reply.pagination.totalCount, matches.length, search);
    assert.equal(reply.averages.provingTimeMiliSeconds, mean * 1000, search);
  }
  assertHas(await call('filters'), {
    circuits: ['all', 'mimc256', 'sha256'],
    frameworks: ['all', 'MoPro', 'Other'],
    languages: ['all', 'barretenberg', 'circom'],
    platforms: ['all', 'Android', 'iOS'],
  });
});

test('pages show every result once, newest first, with the averages of all of them', async () => {
  await upload(...Array.from({ length: 23 }, (_, i) =>
    result(i + 1, { inputSize: i + 1, timestamp: `2026-12-01T10:${10 + i}:00.000Z` })));
  for (const [page, shown] of [
    [1, [23, 22, 21, 20, 19, 18, 17, 16, 15, 14]],
    [2, [13, 12, 11, 10, 9, 8, 7, 6, 5, 4]],
    [3, [3, 2, 1]],
  ]) {
    const reply = await call(`benchmarks?page=${page}&limit=10`);
    assert.deepEqual(seconds(reply), shown);
    assertHas(reply.pagination, { totalCount: 23, totalPages: 3, hasPrevPage: page > 1, hasNextPage: page < 3 });
    assertHas(reply.averages, { provingTimeMiliSeconds: 12000, verificationTimeMiliSeconds: 1200, peakMemoryLoadInPercentage: 60 });
  }
});

test('bad results are refused, and the good one beside them is saved', async () => {
  const bad = [
    result(1, { circuit: undefined }), result(1, { language: '' }), result(1, { deviceInfo: undefined }),
    result(1, { provingTimeMiliSeconds: '1000' }), result(1, { provingTimeMiliSeconds: 1.5 }), result(-1),
    result(3601), result(1, { timestamp: 'yesterday' }), result(1, { benchmarkVersion: '1' }), result(1, { benchmarkVersion: 1.5 }),
  ];
  for (const one of bad) assert.equal((await call('benchmark-result', one)).status, 400, JSON.stringify(one));
  assertHas(await call('benchmark-results', { results: bad }), { status: 400, rejected: bad.length });
  assert.deepEqual(seconds(await call('benchmarks')), []);
  assertHas(await call('benchmark-results', { results: [...bad, result(5)] }), { status: 201, rejected: bad.length });
  assert.deepEqual(seconds(await call('benchmarks')), [5]);
});

test('requests that make no sense are refused', async () => {
  for (const body of ['{"results": [', {}, { results: [] }, { results: 'all' }]) {
    assert.equal((await call('benchmark-results', body)).status, 400, JSON.stringify(body));
  }
  for (const search of ['page=0', 'page=-1', 'page=x', 'limit=0', 'limit=-1', 'limit=x']) {
    assert.equal((await call(`benchmarks?${search}`)).status, 400, search);
  }
});
