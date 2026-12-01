// node --test n8n/licensing/
const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const devices = require('./devices.js');
const link = require('./request_link.js');
const { compose: composeLicenceEmail, signToken: emailSignToken } = require('../checkout/compose_email.js');

const NOW = new Date('2026-12-01T12:00:00.000Z');
const daysAgo = (n) => new Date(NOW.getTime() - n * 86400000).toISOString();
const hex = (c) => c.repeat(64);
const KEY = 'wslm-aaaaa-bbbbb-ccccc-ddddd';

function row(overrides) {
  return Object.assign({
    id: 7,
    license_key: KEY,
    active: true,
    expires: '2099-12-31T00:00:00.000Z',
    plan: 'pro',
    seats: 1,
    email: 'Buyer@Example.com',
    devices: JSON.stringify([
      { id: hex('a'), kind: 'device', first_seen: daysAgo(30), last_seen: daysAgo(1), platform: 'windows', name: 'Windows PC' },
      { id: hex('b'), kind: 'device', first_seen: daysAgo(20), last_seen: daysAgo(3), platform: 'macos', name: 'MacBook' },
      { id: hex('c'), kind: 'device', first_seen: daysAgo(20), last_seen: daysAgo(2), deactivated_at: daysAgo(2) },
      { id: hex('d'), kind: 'device', first_seen: daysAgo(300), last_seen: daysAgo(200) },
      { id: 'ip:203.0.113.5', kind: 'legacy', last_seen: daysAgo(1), ip: '203.0.113.5' },
    ]),
  }, overrides);
}

const call = (body, overrides, extra) => devices.decide(Object.assign({
  row: row(overrides), body: body, headers: { 'x-forwarded-for': '198.51.100.1' }, now: NOW,
}, extra));

test('sha256 and hmac match node:crypto, ASCII and not', () => {
  for (const s of ['', 'abc', 'x'.repeat(55), 'x'.repeat(56), 'x'.repeat(200), 'Grüße — 设备 🖥️']) {
    assert.equal(
      Buffer.from(devices.sha256(devices.utf8(s))).toString('hex'),
      crypto.createHash('sha256').update(s, 'utf8').digest('hex'), s);
  }
  for (const k of ['k', 'x'.repeat(64), 'y'.repeat(100)]) {
    assert.equal(devices.hmacSha256Hex(k, 'message'), crypto.createHmac('sha256', k).update('message').digest('hex'));
  }
});

test('the three copies of the signer agree', () => {
  const exp = 1764590400;
  assert.equal(link.signToken(7, KEY, exp), devices.signToken(7, KEY, exp));
  assert.equal(emailSignToken(7, KEY, 0), devices.signToken(7, KEY, 0));
  assert.equal(devices.signToken(7, KEY.toUpperCase(), 0), devices.signToken(7, KEY, 0));
});

test('the app lists active devices with its key and sees which one it is', () => {
  const r = call({ license: KEY.toUpperCase(), device: hex('b'), action: 'list' });
  assert.equal(r.status, 200);
  assert.equal(r.response.ok, true);
  assert.equal(r.response.device_limit, 3);
  assert.equal(r.response.devices_used, 2);
  assert.deepEqual(r.response.devices.map((d) => d.id), [hex('a'), hex('b')]);
  assert.deepEqual(r.response.devices.map((d) => d.current), [false, true]);
  assert.equal(r.response.devices[1].name, 'MacBook');
  assert.equal(r.devices, null);
  // Nothing in the answer is the key or an address.
  assert.ok(!JSON.stringify(r.response).includes('ddddd'));
  assert.ok(!JSON.stringify(r.response).includes('203.0.113'));
});

test('a wrong key is refused', () => {
  const r = call({ license: 'wslm-zzzzz', action: 'list' }, { license_key: undefined });
  assert.equal(r.status, 401);
  assert.equal(r.response.reason, 'unknown_key');
});

test('deactivate marks the device and the list no longer shows it', () => {
  const r = call({ license: KEY, action: 'deactivate', target: hex('a') });
  assert.equal(r.status, 200);
  assert.deepEqual(r.response.devices.map((d) => d.id), [hex('b')]);
  const stored = r.devices.find((d) => d.id === hex('a'));
  assert.equal(stored.deactivated_at, NOW.toISOString());
  // The legacy note and the stale device are left for the validator to prune.
  assert.equal(r.devices.length, 5);
});

test('deactivate or rename of a device not on the active list is a 404', () => {
  assert.equal(call({ license: KEY, action: 'deactivate', target: hex('c') }).status, 404);
  assert.equal(call({ license: KEY, action: 'deactivate', target: hex('z') }).status, 404);
  assert.equal(call({ license: KEY, action: 'deactivate', target: 'ip:203.0.113.5' }).status, 404);
});

test('rename stores a cleaned label', () => {
  const r = call({ license: KEY, action: 'rename', target: hex('b'), name: '  <Work>\nlaptop ' });
  assert.equal(r.status, 200);
  assert.equal(r.response.devices.find((d) => d.id === hex('b')).name, 'Work laptop');
  assert.equal(call({ license: KEY, action: 'rename', target: hex('b'), name: '  ' }).status, 400);
});

test('unknown actions are refused', () => {
  assert.equal(call({ license: KEY, action: 'delete-everything' }).status, 400);
});

test('the web page gets in with a signed token, the permanent one and a fresh one', () => {
  for (const exp of [0, Math.floor(NOW.getTime() / 1000) + 600]) {
    const token = devices.signToken(7, KEY, exp);
    assert.equal(devices.lookupOf({ token }).by, 'id');
    assert.equal(devices.lookupOf({ token }).value, '7');
    const r = call({ token, action: 'list' });
    assert.equal(r.status, 200, String(exp));
    assert.ok(r.response.devices.every((d) => d.current === false));
  }
});

test('expired, tampered, foreign and malformed tokens are refused', () => {
  const past = Math.floor(NOW.getTime() / 1000) - 1;
  const expired = devices.signToken(7, KEY, past);
  const good = devices.signToken(7, KEY, 0);
  const tampered = good.slice(0, -1) + (good.endsWith('0') ? '1' : '0');
  const otherRow = devices.signToken(8, KEY, 0);
  const otherKey = devices.signToken(7, 'wslm-other', 0);
  for (const token of [expired, tampered, otherRow, otherKey, '7.0.xyz', '', null]) {
    const r = call({ token, action: 'list' });
    assert.equal(r.status, 401, String(token));
  }
  // A replaced key invalidates every link signed with the old one.
  assert.equal(call({ token: good, action: 'list' }, { license_key: 'wslm-new' }).status, 401);
});

test('request bodies arrive as JSON, as a JSON string or as a text/plain key', () => {
  const body = { token: 'x', action: 'list' };
  assert.deepEqual(devices.parseBody(body), body);
  assert.deepEqual(devices.parseBody(JSON.stringify(body)), body);
  assert.deepEqual(devices.parseBody({ [JSON.stringify(body)]: '' }), body);
  assert.deepEqual(devices.parseBody('not json'), {});
  assert.deepEqual(devices.parseBody(undefined), {});
});

test('devices requests are rate limited per address and per key', () => {
  const limits = {};
  let r;
  for (let i = 0; i < 61; i++) r = call({ license: KEY, action: 'list' }, {}, { limits });
  assert.equal(r.status, 429);
  const ipLimits = {};
  for (let i = 0; i < 121; i++) r = call({ license: 'nope', action: 'list' }, { license_key: undefined }, { limits: ipLimits });
  assert.equal(r.status, 429);
});

test('a link request is looked up by the exact address, case aside', () => {
  const r = link.request({ body: { email: ' Buyer@Example.com ' }, headers: {}, now: NOW, limits: {} });
  assert.equal(r.email, 'buyer@example.com');
  assert.equal(r.pattern, 'buyer@example.com');
  assert.equal(link.request({ body: { email: '%@example.com' }, now: NOW, limits: {} }).email, null);
  assert.equal(link.request({ body: { email: 'nope' }, now: NOW, limits: {} }).email, null);
});

test('link requests are rate limited per address and per sender', () => {
  const limits = {};
  const results = [];
  for (let i = 0; i < 4; i++) {
    results.push(link.request({ body: { email: 'a@b.co' }, headers: { 'x-forwarded-for': '1.1.1.' + i }, now: NOW, limits }).reason);
  }
  assert.deepEqual(results, ['ok', 'ok', 'ok', 'rate_limited']);
  const ipLimits = {};
  let last;
  for (let i = 0; i <= link.RATE_PER_IP; i++) {
    last = link.request({ body: { email: `x${i}@b.co` }, headers: { 'x-forwarded-for': '9.9.9.9' }, now: NOW, limits: ipLimits });
  }
  assert.equal(last.reason, 'rate_limited');
});

test('the link email goes to the address on file, one link per usable licence, valid for an hour', () => {
  const rows = [
    row(),
    row({ id: 9, license_key: 'wslm-fffff', plan: 'commercial' }),
    row({ id: 10, license_key: 'wslm-ggggg', active: false }),
    row({ id: 11, license_key: 'wslm-hhhhh', email: 'buyer_x@example.com' }),
  ];
  const mail = link.compose({ email: 'buyer@example.com', rows, now: NOW });
  assert.equal(mail.send, true);
  assert.equal(mail.to, 'Buyer@Example.com');
  const urls = mail.text.match(/https:\/\/wslmanager\.com\/devices\/\?t=\S+/g);
  assert.equal(urls.length, 2);
  const tokens = urls.map((u) => decodeURIComponent(u.split('?t=')[1]));
  assert.ok(devices.verifyToken(tokens[0], row(), NOW));
  assert.ok(devices.verifyToken(tokens[1], rows[1], NOW));
  assert.ok(!devices.verifyToken(tokens[0], row(), new Date(NOW.getTime() + link.LINK_TTL_MS + 1000)));
  // The key itself is never in the email, only its first characters.
  assert.ok(!mail.text.includes('ddddd'));
  assert.ok(!mail.html.includes('ddddd'));
});

test('no match, no email', () => {
  assert.equal(link.compose({ email: 'other@example.com', rows: [row()], now: NOW }).send, false);
  assert.equal(link.compose({ email: null, rows: [row()], now: NOW }).send, false);
  assert.equal(link.compose({ email: 'buyer@example.com', rows: [{}], now: NOW }).send, false);
});

test('the licence email links to the device page with a permanent token for the saved row', () => {
  const licence = { license_key: KEY, plan: 'pro', seats: 1, email: 'a@b.c', session_id: 'cs_1', expires: '2099-12-31T00:00:00.000Z' };
  const mail = composeLicenceEmail(licence, 7);
  const url = mail.text.match(/Manage your devices: (\S+)/)[1];
  const token = decodeURIComponent(url.split('?t=')[1]);
  assert.ok(devices.verifyToken(token, row(), new Date('2040-01-01T00:00:00Z')));
  assert.ok(mail.html.includes('Manage your devices'));
  assert.match(mail.html, /up to three/);
  // No row id: the page's request-a-link form instead.
  assert.match(composeLicenceEmail(licence).text, /Manage your devices: https:\/\/wslmanager\.com\/devices\/$/m);
});

test('the workflow export embeds these files and wires both endpoints', () => {
  const wf = JSON.parse(fs.readFileSync(path.join(__dirname, 'wsl-manager-licensing.workflow.json'), 'utf8'));
  const node = (name) => wf.nodes.find((n) => n.name === name);
  for (const [name, file] of [
    ['Devices lookup', 'devices.js'],
    ['Devices decide', 'devices.js'],
    ['Link request', 'request_link.js'],
    ['Compose link email', 'request_link.js'],
  ]) {
    assert.ok(node(name), name);
    assert.equal(node(name).parameters.jsCode, fs.readFileSync(path.join(__dirname, file), 'utf8'), name);
  }
  assert.equal(node('Devices').parameters.path, 'wsl-manager/devices');
  assert.equal(node('Devices link').parameters.path, 'wsl-manager/devices/link');
  const next = (name, out = 0) => wf.connections[name].main[out].map((c) => c.node);
  assert.deepEqual(next('Devices'), ['Devices lookup']);
  assert.deepEqual(next('By key?', 0), ['Find by key']);
  assert.deepEqual(next('By key?', 1), ['Find by id']);
  assert.deepEqual(next('Find by key'), ['Devices decide']);
  assert.deepEqual(next('Find by id'), ['Devices decide']);
  assert.deepEqual(next('Devices decide'), ['Respond devices']);
  assert.deepEqual(next('Device list changed'), ['Store device list']);
  assert.deepEqual(next('Compose link email'), ['Respond link']);
  assert.deepEqual(next('Send link?'), ['Send link email']);
});
