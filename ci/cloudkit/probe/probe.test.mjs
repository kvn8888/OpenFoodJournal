import test from 'node:test';
import assert from 'node:assert/strict';
import { probe } from './probe.mjs';

function fakeApi({ user = 'test-user', failUpdate = false, failZone = false } = {}) {
  const calls = [];
  const records = new Map();
  let zone;
  const api = {
    async getSessionUser(args) { calls.push(['identity', args]); return { result: { user: { userRecordName: user } } }; },
    async createZone(args) {
      assert.equal(args.environment, 'PRODUCTION');
      assert.equal(args.databaseType, 'PRIVATE');
      assert.match(args.body.zoneName, /^OFJ-schema-canary-[a-f0-9-]{36}$/);
      zone = args.body.zoneName;
      calls.push(['zone', args]);
      if (failZone) throw Error('zone failed');
      return { result: { zone: { zoneName: zone } } };
    },
    async createRecord(args) {
      assert.equal(args.zoneName, zone);
      assert(args.body.recordName.startsWith(zone + '-'));
      const record = { ...args.body, recordChangeTag: 'tag' };
      records.set(record.recordName, record);
      calls.push(['create', args]); return { result: { record } };
    },
    async getRecord(args) {
      assert.equal(args.zoneName, zone);
      assert(records.has(args.recordName));
      assert(args.requestedFields.length);
      calls.push(['read', args]); return { result: { record: records.get(args.recordName) } };
    },
    async updateRecord(args) {
      assert.equal(args.zoneName, zone);
      assert.equal(args.body.recordChangeTag, 'tag');
      calls.push(['update', args]);
      if (failUpdate) throw Error('update failed');
      Object.assign(records.get(args.recordName).fields, args.body.fields);
      return { result: { record: records.get(args.recordName) } };
    },
    async deleteRecord(args) {
      assert.equal(args.zoneName, zone);
      assert(records.delete(args.recordName));
      calls.push(['delete', args]);
    },
    async deleteZone(args) {
      assert.equal(args.zoneName, zone);
      records.clear(); calls.push(['clean', args]);
    },
  };
  return { api, calls, records };
}

test('only generated names in a new private zone are written and removed', async () => {
  const { api, calls, records } = fakeApi();
  const evidence = await probe(api, 'iCloud.test', 'test-user');
  assert.equal(evidence.result, 'passed');
  assert.equal(records.size, 0);
  assert.deepEqual(calls.map(c => c[0]), ['identity', 'zone', 'create', 'create', 'create', 'read', 'read', 'read', 'update', 'read', 'delete', 'delete', 'delete', 'clean']);
});

test('wrong account blocks before any mutation', async () => {
  const { api, calls } = fakeApi({ user: 'not-the-test-user' });
  await assert.rejects(probe(api, 'iCloud.test', 'test-user'), /Wrong canary/);
  assert.deepEqual(calls.map(c => c[0]), ['identity']);
});

test('on failure, deletes only the owned generated zone', async () => {
  const { api, calls, records } = fakeApi({ failUpdate: true });
  await assert.rejects(probe(api, 'iCloud.test', 'test-user'), /update failed/);
  assert.equal(calls.at(-1)[0], 'clean');
  assert.equal(records.size, 0);
});

test('unconfirmed zone creation does not delete a zone', async () => {
  const { api, calls } = fakeApi({ failZone: true });
  await assert.rejects(probe(api, 'iCloud.test', 'test-user'), /zone failed/);
  assert.deepEqual(calls.map(c => c[0]), ['identity', 'zone']);
});
