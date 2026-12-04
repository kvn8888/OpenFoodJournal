import { randomUUID } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { pathToFileURL } from 'node:url';
import db from '@apple/cktool.database';
import target from '@apple/cktool.target.nodejs';

const str = value => db.createCKDBRecordFieldStringValue({ value });
const number = value => db.createCKDBRecordFieldDoubleValue({ value });
const bytes = value => db.createCKDBRecordFieldBytesValue({ value });
const timestamp = value => db.createCKDBRecordFieldTimestampValue({ value });

async function request(api, method, args) {
  const operation = api[method](args);
  let timer;
  try {
    return await Promise.race([
      operation,
      new Promise((_, reject) => {
        timer = setTimeout(() => {
          operation.cancel?.();
          reject(new Error(method + ' timed out'));
        }, 15_000);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}

// Deliberately not a SwiftData store: direct server-field acceptance only.
// The private zone is new and unpredictable, never a Core Data mirror zone.
export async function probe(api, containerId, expectedUser, log = () => {}) {
  assert(expectedUser, 'Dedicated canary user identity required');
  const scope = { containerId, environment: db.CKEnvironment.PRODUCTION };
  const user = await request(api, 'getSessionUser', scope);
  assert.equal(user.result.user.userRecordName === expectedUser, true, 'Wrong canary Apple Account');
  const namespace = 'OFJ-schema-canary-' + randomUUID();
  const database = { ...scope, databaseType: db.CKDatabaseType.PRIVATE };
  const zone = { ...database, zoneName: namespace };
  const ids = { day: namespace + '-day', entry: namespace + '-entry', food: namespace + '-food' };
  const created = [];
  let ownsZone = false;
  async function create(key, recordType, fields) {
    const recordName = ids[key];
    const result = await request(api, 'createRecord', { ...zone, body: { recordName, recordType, fields } });
    assert.equal(result.result.record.recordName, recordName);
    created.push(recordName);
  }
  async function read(key, requestedFields) {
    const { result } = await request(api, 'getRecord', { ...zone, recordName: ids[key], requestedFields });
    assert.equal(result.record.recordName, ids[key]);
    return result.record;
  }
  try {
    log('Creating isolated canary zone ' + namespace);
    const result = await request(api, 'createZone', { ...database, body: { zoneName: namespace, zoneType: 'REGULAR_CUSTOM_ZONE' } });
    assert.equal(result.result.zone.zoneName, namespace);
    ownsZone = true;
    await create('day', 'CD_DailyLog', {
      CD_id: str(randomUUID()), CD_entityName: str('DailyLog'), CD_date: timestamp(new Date('2026-01-01T00:00:00Z')),
    });
    await create('entry', 'CD_NutritionEntry', {
      CD_id: str(randomUUID()), CD_entityName: str('NutritionEntry'), CD_dailyLog: str(ids.day),
      CD_name: str(namespace), CD_calories: number(0),
    });
    await create('food', 'CD_SavedFood', {
      CD_id: str(randomUUID()), CD_entityName: str('SavedFood'), CD_name: str(namespace), CD_calories: number(0),
    });
    const entry = await read('entry', ['CD_dailyLog', 'CD_calories']);
    assert.equal(entry.fields.CD_dailyLog.value, ids.day);
    assert.equal(entry.fields.CD_calories.value, 0);
    await read('day', ['CD_id']);
    const food = await read('food', ['CD_brand', 'CD_name', 'CD_iconReferenceData']);
    assert(food.fields.CD_brand?.value == null && food.fields.CD_iconReferenceData?.value == null);
    const marker = new Uint8Array([1, 2, 3, 4]);
    const generation = randomUUID();
    await request(api, 'updateRecord', { ...zone, recordName: ids.food, body: {
      recordType: 'CD_SavedFood', recordChangeTag: food.recordChangeTag,
      fields: { CD_iconGenerationID: str(generation), CD_iconReferenceData: bytes(marker), CD_pendingIconReferenceData: bytes(marker) },
    } });
    const updated = await read('food', ['CD_iconGenerationID', 'CD_iconReferenceData', 'CD_pendingIconReferenceData']);
    assert.equal(updated.fields.CD_iconGenerationID.value, generation);
    assert.deepEqual(Array.from(updated.fields.CD_iconReferenceData.value), Array.from(marker));
    assert.deepEqual(Array.from(updated.fields.CD_pendingIconReferenceData.value), Array.from(marker));
    // Delete only record names returned by this run, then the exclusively owned zone.
    for (const recordName of [...created].reverse()) {
      await request(api, 'deleteRecord', { ...zone, recordName });
    }
  } finally {
    if (ownsZone) {
      await request(api, 'deleteZone', zone);
      log('Cleaned canary zone ' + namespace);
    } else {
      log('Zone creation not confirmed; no cleanup attempted. Inspect only ' + namespace);
    }
  }
  return { result: 'passed', container: containerId, environment: 'production', checkedAt: new Date().toISOString() };
}

async function main() {
  const token = process.env.CLOUDKIT_CANARY_USER_TOKEN;
  const user = process.env.CLOUDKIT_CANARY_USER_ID;
  const lane = process.env.LANE;
  assert(token && user, 'Missing dedicated canary user token or identity');
  assert(['preview', 'production'].includes(lane), 'Invalid lane');
  const receipt = JSON.parse(readFileSync(process.env.SCHEMA_EVIDENCE, 'utf8'));
  const config = JSON.parse(readFileSync('ci/release-config.json', 'utf8'));
  const container = lane === 'preview' ? config.preview.cloudKitContainerIdentifier : config.cloudKitContainerIdentifier;
  assert(receipt.result === 'compatible' && receipt.environment === 'production' && receipt.container === container);
  const api = new db.PromisesApi({ configuration: target.createConfiguration(), security: { UserTokenAuth: token } });
  const result = await probe(api, container, user, console.log);
  writeFileSync(process.env.PROBE_EVIDENCE, JSON.stringify({ ...result, schemaSHA256: receipt.schemaSHA256, commitSHA: receipt.commitSHA }, null, 2) + '\n');
  console.log('Production synthetic field/relationship probe passed');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  // Never dump API responses or errors that could contain token/account data.
  main().catch(() => { console.error('CloudKit canary failed. Check dedicated account, schema or isolated-zone cleanup.'); process.exitCode = 1; });
}
