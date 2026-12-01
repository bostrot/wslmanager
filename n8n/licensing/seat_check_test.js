// node --test n8n/licensing/
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const seat = require('./seat_check.js');
const { decide } = seat;

const NOW = new Date('2026-12-01T12:00:00.000Z');
const daysAgo = (n) => new Date(NOW.getTime() - n * 86400000).toISOString();
const hex = (c) => c.repeat(64);

function row(overrides) {
  return Object.assign({
    id: 7,
    license_key: 'wslm-aaaaa-bbbbb-ccccc-ddddd',
    active: true,
    expires: '2099-12-31T00:00:00.000Z',
    plan: 'pro',
    is_trial: false,
    seats: 1,
    email: 'buyer@example.com',
    devices: null,
  }, overrides);
}

function req(query, headers) {
  return {
    query: Object.assign({ license: 'WSLM-AAAAA-BBBBB-CCCCC-DDDDD' }, query),
    headers: Object.assign({ 'user-agent': 'Dart/3.9 (dart:io)', 'x-forwarded-for': '203.0.113.5' }, headers),
    now: NOW,
  };
}

// Runs a sequence of requests against one row, threading the devices column
// through like the workflow does. Each step is [daysBeforeNow, query].
function replay(startRow, steps) {
  let devices = startRow.devices;
  const out = [];
  for (const [days, query] of steps) {
    const r = decide(Object.assign(req(query), {
      row: row(Object.assign({}, startRow, { devices })),
      now: new Date(NOW.getTime() - days * 86400000),
    }));
    if (r.devices) devices = JSON.stringify(r.devices);
    out.push(r);
  }
  return { results: out, devices: JSON.parse(devices || '[]') };
}

const activate = (c, extra) => Object.assign({ device: hex(c), action: 'activate' }, extra);
const revalidate = (c, extra) => Object.assign({ device: hex(c), action: 'revalidate' }, extra);

test('unknown key is rejected without writing', () => {
  const r = decide(Object.assign(req({}), { row: {} }));
  assert.equal(r.valid, false);
  assert.equal(r.reason, 'unknown_key');
  assert.equal(r.response.valid, false);
  assert.equal(r.devices, null);
});

test('inactive and expired rows are rejected as before', () => {
  assert.equal(decide(Object.assign(req({}), { row: row({ active: false }) })).reason, 'inactive');
  assert.equal(decide(Object.assign(req({}), { row: row({ expires: '2020-01-01T00:00:00.000Z' }) })).reason, 'expired');
  assert.equal(decide(Object.assign(req({}), { row: row({ expires: null }) })).reason, 'expired');
});

test('legacy request without a device stays valid and is only noted', () => {
  const r = decide(Object.assign(req({}), { row: row() }));
  assert.equal(r.valid, true);
  assert.equal(r.response.enforced, false);
  assert.equal(r.devices.length, 1);
  assert.equal(r.devices[0].kind, 'legacy');
  assert.equal(r.devices[0].id, 'ip:203.0.113.5');
});

test('a Pro key is active on three devices and refuses the fourth', () => {
  const { results, devices } = replay({}, [
    [3, activate('a', { platform: 'windows', name: 'Windows PC' })],
    [2, activate('b', { platform: 'macos', name: 'MacBook' })],
    [1, activate('c')],
    [0, activate('d')],
  ]);
  assert.deepEqual(results.map((r) => r.valid), [true, true, true, false]);
  const refused = results[3];
  assert.equal(refused.reason, 'device_limit');
  assert.equal(refused.response.device_limit, 3);
  assert.equal(refused.response.devices_used, 3);
  assert.match(refused.response.message, /Deactivate one/);
  // A refused device is not written down.
  assert.equal(refused.devices, null);
  assert.equal(devices.length, 3);
  assert.equal(devices.find((d) => d.id === hex('a')).platform, 'windows');
  assert.equal(devices.find((d) => d.id === hex('b')).name, 'MacBook');
  assert.equal(results[2].response.devices_used, 3);
});

test('a device on the list keeps validating at the limit, and nothing is displaced', () => {
  const { results } = replay({}, [
    [5, activate('a')], [5, activate('b')], [5, activate('c')],
    [4, activate('d')],
    [1, revalidate('a')], [1, revalidate('b')], [1, revalidate('c')],
    [0, activate('a')],
  ]);
  assert.equal(results[3].reason, 'device_limit');
  assert.deepEqual(results.slice(4).map((r) => r.valid), [true, true, true, true]);
  assert.deepEqual(results.slice(4).map((r) => r.reason), ['known', 'known', 'known', 'known']);
});

test('a re-check from a device the row has never seen is an activation, under the limit', () => {
  const ok = replay({}, [[0, revalidate('a')]]);
  assert.equal(ok.results[0].valid, true);
  assert.equal(ok.results[0].reason, 'activated');
  const full = replay({}, [[1, activate('a')], [1, activate('b')], [1, activate('c')], [0, revalidate('d')]]);
  assert.equal(full.results[3].reason, 'device_limit');
});

test('a deactivated device is told so on re-check and gets back in by entering the key, if there is room', () => {
  const start = JSON.stringify([
    { id: hex('a'), kind: 'device', first_seen: daysAgo(9), last_seen: daysAgo(1), activated_at: daysAgo(9), deactivated_at: daysAgo(1) },
    { id: hex('b'), kind: 'device', first_seen: daysAgo(9), last_seen: daysAgo(1), activated_at: daysAgo(9) },
  ]);
  const { results, devices } = replay({ devices: start }, [
    [0, revalidate('a')],
    [0, activate('a')],
  ]);
  assert.equal(results[0].valid, false);
  assert.equal(results[0].reason, 'deactivated');
  assert.equal(results[0].devices, null);
  assert.equal(results[1].valid, true);
  assert.equal(devices.find((d) => d.id === hex('a')).deactivated_at, undefined);
});

test('deactivating frees the slot for a new device', () => {
  const start = JSON.stringify(['a', 'b', 'c'].map((c, i) => ({
    id: hex(c), kind: 'device', first_seen: daysAgo(10), last_seen: daysAgo(1), activated_at: daysAgo(10 - i),
    ...(c === 'b' ? { deactivated_at: daysAgo(0) } : {}),
  })));
  const r = replay({ devices: start }, [[0, activate('d')], [0, activate('b')]]);
  assert.equal(r.results[0].valid, true);
  // b was deactivated and its slot went to d; coming back it hits the limit.
  assert.equal(r.results[1].reason, 'device_limit');
});

test('a device unseen for 180 days frees its slot and drops off the row', () => {
  const start = JSON.stringify([
    { id: hex('a'), kind: 'device', first_seen: daysAgo(400), last_seen: daysAgo(181), activated_at: daysAgo(400) },
    { id: hex('b'), kind: 'device', first_seen: daysAgo(10), last_seen: daysAgo(1), activated_at: daysAgo(10) },
    { id: hex('c'), kind: 'device', first_seen: daysAgo(10), last_seen: daysAgo(170), activated_at: daysAgo(10) },
  ]);
  const { results, devices } = replay({ devices: start }, [[0, activate('d')]]);
  assert.equal(results[0].valid, true);
  assert.deepEqual(devices.map((d) => d.id).sort(), [hex('b'), hex('c'), hex('d')]);
});

test('grandfathered: a key already over the limit keeps every existing device and refuses new ones', () => {
  const start = JSON.stringify(['a', 'b', 'c', 'e', 'f'].map((c) => ({
    id: hex(c), kind: 'device', first_seen: daysAgo(30), last_seen: daysAgo(3), activated_at: daysAgo(30),
  })));
  const { results } = replay({ devices: start }, [
    [0, revalidate('a')], [0, revalidate('e')], [0, revalidate('f')], [0, activate('f')],
    [0, activate('z')],
  ]);
  assert.deepEqual(results.map((r) => r.valid), [true, true, true, true, false]);
  assert.equal(results[0].response.devices_used, 5);
  assert.equal(results[4].reason, 'device_limit');
  assert.equal(results[4].response.devices_used, 5);
});

test('grandfathered: devices the old one-seat rule displaced count as known', () => {
  // The seat era wrote `denied_at` on a displaced PC; it is a device now.
  const start = JSON.stringify([
    { id: 'raw-uuid-1', kind: 'device', first_seen: daysAgo(60), last_seen: daysAgo(20), activated_at: daysAgo(60), denied_at: daysAgo(20) },
    { id: 'raw-uuid-2', kind: 'device', first_seen: daysAgo(20), last_seen: daysAgo(2), activated_at: daysAgo(20) },
  ]);
  const r = replay({ devices: start }, [[0, { device: 'raw-uuid-1', action: 'revalidate' }]]);
  assert.equal(r.results[0].valid, true);
});

test('an install moving from its raw id to the hashed one keeps one entry', () => {
  const start = JSON.stringify([
    { id: 'raw-uuid-1', kind: 'device', first_seen: daysAgo(60), last_seen: daysAgo(2), activated_at: daysAgo(60) },
    { id: 'raw-uuid-2', kind: 'device', first_seen: daysAgo(20), last_seen: daysAgo(2), activated_at: daysAgo(20) },
    { id: 'raw-uuid-3', kind: 'device', first_seen: daysAgo(20), last_seen: daysAgo(2), activated_at: daysAgo(20) },
  ]);
  const { results, devices } = replay({ devices: start }, [
    [0, revalidate('a', { previous: 'raw-uuid-1', platform: 'windows', name: 'Windows PC' })],
  ]);
  assert.equal(results[0].valid, true);
  assert.equal(results[0].reason, 'known');
  assert.equal(devices.length, 3);
  const moved = devices.find((d) => d.id === hex('a'));
  assert.equal(moved.first_seen, daysAgo(60));
  assert.equal(moved.name, 'Windows PC');
  assert.ok(!devices.some((d) => d.id === 'raw-uuid-1'));
});

test('previous cannot be used to take over another device that already exists', () => {
  const start = JSON.stringify([
    { id: hex('a'), kind: 'device', first_seen: daysAgo(60), last_seen: daysAgo(2), activated_at: daysAgo(60) },
    { id: hex('b'), kind: 'device', first_seen: daysAgo(20), last_seen: daysAgo(2), activated_at: daysAgo(20) },
  ]);
  const { devices } = replay({ devices: start }, [[0, revalidate('a', { previous: hex('b') })]]);
  assert.deepEqual(devices.map((d) => d.id).sort(), [hex('a'), hex('b')]);
});

test('a user-edited name survives the app sending its default label', () => {
  const start = JSON.stringify([
    { id: hex('a'), kind: 'device', first_seen: daysAgo(6), last_seen: daysAgo(6), activated_at: daysAgo(6), name: 'Work laptop' },
  ]);
  const { devices } = replay({ devices: start }, [[0, revalidate('a', { name: 'Windows PC' })]]);
  assert.equal(devices[0].name, 'Work laptop');
});

test('commercial seats multiply the device limit', () => {
  const steps = 'abcdefg'.split('').map((c) => [0, activate(c)]);
  const { results } = replay({ seats: 2, plan: 'commercial' }, steps);
  assert.deepEqual(results.map((r) => r.valid), [true, true, true, true, true, true, false]);
  assert.equal(results[6].response.device_limit, 6);
});

test('seats is coerced: strings work, nonsense means one seat', () => {
  assert.equal(seat.deviceLimit(row({ seats: '2' })), 6);
  assert.equal(seat.deviceLimit(row({ seats: 'x' })), 3);
  assert.equal(seat.deviceLimit(row({ seats: 0 })), 3);
});

test('rate limits per key and per address, in hourly windows', () => {
  const limits = {};
  const run = (headers) => decide(Object.assign(req(revalidate('a'), headers), { row: row(), limits }));
  for (let i = 0; i < seat.RATE_PER_KEY; i++) assert.equal(run().valid, true);
  const r = run();
  assert.equal(r.valid, false);
  assert.equal(r.reason, 'rate_limited');
  assert.equal(r.devices, null);

  // A new hour starts over.
  const later = decide(Object.assign(req(revalidate('a')), {
    row: row(), limits, now: new Date(NOW.getTime() + 3600 * 1000),
  }));
  assert.equal(later.valid, true);

  // Guessing keys from one address runs into the address limit.
  const ipLimits = {};
  let last;
  for (let i = 0; i <= seat.RATE_PER_IP; i++) {
    last = decide(Object.assign(req({}), { row: {}, limits: ipLimits }));
  }
  assert.equal(last.reason, 'rate_limited');
});

test('stale devices are pruned and the row is capped', () => {
  const many = [];
  for (let i = 0; i < 80; i++) {
    many.push({ id: 'd' + i, kind: 'device', first_seen: daysAgo(10), last_seen: daysAgo(i % 5), activated_at: daysAgo(10), deactivated_at: daysAgo(1) });
  }
  const { devices } = replay({ devices: JSON.stringify(many) }, [[0, activate('a')]]);
  assert.ok(devices.length <= seat.MAX_ENTRIES);
  assert.ok(devices.some((d) => d.id === hex('a')));
});

test('legacy entries are capped to the most recent few', () => {
  const steps = [];
  for (let i = 0; i < 30; i++) steps.push([30 - i, {}]);
  let devices = null;
  for (let i = 0; i < 30; i++) {
    const r = decide(Object.assign(req({}, { 'x-forwarded-for': '198.51.100.' + i }), {
      row: row({ devices }), now: new Date(NOW.getTime() - (30 - i) * 86400000),
    }));
    devices = JSON.stringify(r.devices);
  }
  const parsed = JSON.parse(devices);
  assert.equal(parsed.length, seat.MAX_LEGACY_ENTRIES);
  assert.ok(parsed.some((d) => d.id === 'ip:198.51.100.29'));
});

test('garbage in the devices column is treated as empty', () => {
  for (const junk of ['not json', '{"a":1}', '[1,2,null]', 42]) {
    const r = decide(Object.assign(req(activate('a')), { row: row({ devices: junk }) }));
    assert.equal(r.valid, true, String(junk));
    assert.equal(r.devices.length, 1);
  }
});

test('device ids, names and platforms are sanitised', () => {
  assert.equal(seat.normalizeDeviceId('  ABC-123_x:y.z  '), 'ABC-123_x:y.z');
  assert.equal(seat.normalizeDeviceId('has space'), null);
  assert.equal(seat.normalizeDeviceId('x'.repeat(65)), null);
  assert.equal(seat.normalizeDeviceId(''), null);
  assert.equal(seat.normalizeDeviceId(['a']), null);
  assert.equal(seat.normalizeName('  <b>My\nPC</b>  '), 'b My PC /b');
  assert.equal(seat.normalizeName('x'.repeat(80)).length, 40);
  assert.equal(seat.normalizeName('   '), null);
  const r = decide(Object.assign(req(activate('a', { platform: 'Amiga' })), { row: row() }));
  assert.equal(r.devices[0].platform, undefined);
  // An unusable device id falls back to the legacy path rather than failing.
  const legacy = decide(Object.assign(req({ device: '<script>' }), { row: row() }));
  assert.equal(legacy.valid, true);
  assert.equal(legacy.response.enforced, false);
});

test('device entries carry no address or user agent', () => {
  const r = decide(Object.assign(req(activate('a', { platform: 'macos', name: 'MacBook' })), { row: row() }));
  assert.deepEqual(Object.keys(r.devices[0]).sort(),
    ['activated_at', 'first_seen', 'id', 'kind', 'last_seen', 'name', 'platform']);
});

test('client ip prefers the proxy headers in order and tolerates none', () => {
  assert.equal(seat.clientIp({ 'cf-connecting-ip': '1.1.1.1', 'x-real-ip': '2.2.2.2', 'x-forwarded-for': '3.3.3.3, 4.4.4.4' }), '1.1.1.1');
  assert.equal(seat.clientIp({ 'x-real-ip': '2.2.2.2', 'x-forwarded-for': '3.3.3.3, 4.4.4.4' }), '2.2.2.2');
  assert.equal(seat.clientIp({ 'x-forwarded-for': '3.3.3.3, 4.4.4.4' }), '3.3.3.3');
  assert.equal(seat.clientIp({}), 'unknown');
  assert.equal(seat.clientIp(undefined), 'unknown');
});

test('the workflow export embeds this exact file in its Code node', () => {
  const dir = __dirname;
  const src = fs.readFileSync(path.join(dir, 'seat_check.js'), 'utf8');
  const wf = JSON.parse(fs.readFileSync(path.join(dir, 'wsl-manager-licensing.workflow.json'), 'utf8'));
  const node = wf.nodes.find((n) => n.name === 'Seat check');
  assert.ok(node, 'Seat check node present');
  assert.equal(node.type, 'n8n-nodes-base.code');
  assert.equal(node.parameters.jsCode, src);
});
