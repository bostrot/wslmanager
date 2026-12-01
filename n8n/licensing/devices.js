// Device list for `POST /webhook/wsl-manager/devices`.
//
// This file is the body of the "Devices decide" Code node in
// wsl-manager-licensing.workflow.json, verbatim — devices_test.js fails if
// the two drift.
//
// Two callers, two ways in:
//
//  * The app, with the licence key itself (`{license, device, action}`). The
//    key is the credential: whoever has it could activate anyway.
//  * The web page the licence email links to, with a signed token
//    (`{token, action}`) — see signToken(). The token names the row by id
//    and is an HMAC keyed with the licence key, so it reveals nothing about
//    the key, cannot be forged without it, and stops working if the key is
//    ever replaced. A token from the licence email does not expire (it is
//    no more powerful than the key printed next to it); one sent from the
//    "email me a link" form does, after LINK_TTL_MS.
//
// Actions: `list`, `deactivate` (`target` = device id) and `rename`
// (`target`, `name`). The body arrives as JSON, or as a JSON string when the
// web page posts it as text/plain to stay a CORS "simple request".

const STALE_DAYS = 180;
const DAY_MS = 24 * 60 * 60 * 1000;
const DEVICES_PER_SEAT = 3;
const LINK_TTL_MS = 60 * 60 * 1000;

const RATE_PER_KEY = 60;
const RATE_PER_IP = 120;
const RATE_WINDOW_MS = 60 * 60 * 1000;

// --- SHA-256 / HMAC, because a Code node cannot require('crypto') here ------
const K256 = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

function utf8(str) {
  const out = [];
  for (const ch of String(str)) {
    const c = ch.codePointAt(0);
    if (c < 0x80) out.push(c);
    else if (c < 0x800) out.push(0xc0 | (c >> 6), 0x80 | (c & 63));
    else if (c < 0x10000) out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    else out.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
  }
  return out;
}

function sha256(bytes) {
  const h = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
  const msg = bytes.slice();
  const bitLen = bytes.length * 8;
  msg.push(0x80);
  while (msg.length % 64 !== 56) msg.push(0);
  for (let i = 7; i >= 0; i--) msg.push(i >= 4 ? 0 : (bitLen >>> (i * 8)) & 0xff);
  const w = new Array(64);
  for (let off = 0; off < msg.length; off += 64) {
    for (let i = 0; i < 16; i++) {
      w[i] = (msg[off + i * 4] << 24) | (msg[off + i * 4 + 1] << 16)
        | (msg[off + i * 4 + 2] << 8) | msg[off + i * 4 + 3];
    }
    for (let i = 16; i < 64; i++) {
      const a = w[i - 15], b = w[i - 2];
      const s0 = ((a >>> 7) | (a << 25)) ^ ((a >>> 18) | (a << 14)) ^ (a >>> 3);
      const s1 = ((b >>> 17) | (b << 15)) ^ ((b >>> 19) | (b << 13)) ^ (b >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) | 0;
    }
    let [a, b, c, d, e, f, g, hh] = h;
    for (let i = 0; i < 64; i++) {
      const S1 = ((e >>> 6) | (e << 26)) ^ ((e >>> 11) | (e << 21)) ^ ((e >>> 25) | (e << 7));
      const ch = (e & f) ^ (~e & g);
      const t1 = (hh + S1 + ch + K256[i] + w[i]) | 0;
      const S0 = ((a >>> 2) | (a << 30)) ^ ((a >>> 13) | (a << 19)) ^ ((a >>> 22) | (a << 10));
      const maj = (a & b) ^ (a & c) ^ (b & c);
      const t2 = (S0 + maj) | 0;
      hh = g; g = f; f = e; e = (d + t1) | 0; d = c; c = b; b = a; a = (t1 + t2) | 0;
    }
    h[0] = (h[0] + a) | 0; h[1] = (h[1] + b) | 0; h[2] = (h[2] + c) | 0; h[3] = (h[3] + d) | 0;
    h[4] = (h[4] + e) | 0; h[5] = (h[5] + f) | 0; h[6] = (h[6] + g) | 0; h[7] = (h[7] + hh) | 0;
  }
  const out = [];
  for (const x of h) out.push((x >>> 24) & 0xff, (x >>> 16) & 0xff, (x >>> 8) & 0xff, x & 0xff);
  return out;
}

function hmacSha256Hex(key, message) {
  let k = utf8(key);
  if (k.length > 64) k = sha256(k);
  while (k.length < 64) k.push(0);
  const inner = sha256(k.map((b) => b ^ 0x36).concat(utf8(message)));
  const outer = sha256(k.map((b) => b ^ 0x5c).concat(inner));
  return outer.map((b) => b.toString(16).padStart(2, '0')).join('');
}

// --- Tokens -----------------------------------------------------------------

// `<row id>.<expiry in unix seconds, 0 = none>.<signature>`.
function signToken(rowId, licenseKey, expiresAtSec) {
  const exp = Math.max(0, Math.floor(Number(expiresAtSec) || 0));
  const body = `${rowId}.${exp}`;
  const sig = hmacSha256Hex(String(licenseKey).toLowerCase(), `wslm-devices:${body}`).slice(0, 32);
  return `${body}.${sig}`;
}

function parseToken(token) {
  const m = /^(\d{1,12})\.(\d{1,12})\.([0-9a-f]{32})$/.exec(String(token || '').trim());
  return m ? { rowId: m[1], exp: Number(m[2]), sig: m[3] } : null;
}

function constantTimeEqual(a, b) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function verifyToken(token, row, now) {
  const t = parseToken(token);
  if (!t || !row || !row.license_key || String(row.id) !== t.rowId) return false;
  if (t.exp !== 0 && now.getTime() > t.exp * 1000) return false;
  const expected = signToken(t.rowId, row.license_key, t.exp).split('.')[2];
  return constantTimeEqual(expected, t.sig);
}

// --- Request ----------------------------------------------------------------

function parseBody(raw) {
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) {
    // A text/plain post can arrive as `{ "<json>": "" }` or as a raw string
    // depending on how the webhook parsed it.
    const keys = Object.keys(raw);
    if (keys.length === 1 && raw[keys[0]] === '' && keys[0].startsWith('{')) {
      return parseBody(keys[0]);
    }
    return raw;
  }
  if (typeof raw === 'string' && raw.trim()) {
    try {
      const parsed = JSON.parse(raw);
      return parsed && typeof parsed === 'object' ? parsed : {};
    } catch (e) {
      return {};
    }
  }
  return {};
}

// Which row the request names, for the two lookups in front of this node.
function lookupOf(body) {
  const license = String(body.license || '').trim().toLowerCase();
  if (license) return { by: 'key', value: license };
  const t = parseToken(body.token);
  if (t) return { by: 'id', value: t.rowId };
  return { by: 'none', value: '' };
}

function clientIp(headers) {
  const h = headers || {};
  const forwarded = String(h['x-forwarded-for'] || '').split(',')[0].trim();
  return String(h['cf-connecting-ip'] || h['x-real-ip'] || forwarded || 'unknown');
}

function rateLimited(state, bucket, limit, now) {
  if (!state || typeof state !== 'object') return false;
  const window = Math.floor(now.getTime() / RATE_WINDOW_MS);
  if (state.window !== window) {
    state.window = window;
    state.hits = {};
  }
  if (!state.hits || typeof state.hits !== 'object') state.hits = {};
  const hits = (state.hits[bucket] || 0) + 1;
  state.hits[bucket] = hits;
  return hits > limit;
}

function parseDevices(raw) {
  if (Array.isArray(raw)) return raw.filter((d) => d && typeof d.id === 'string');
  if (typeof raw !== 'string' || !raw.trim()) return [];
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed.filter((d) => d && typeof d.id === 'string') : [];
  } catch (e) {
    return [];
  }
}

function time(value) {
  const t = Date.parse(value);
  return Number.isNaN(t) ? 0 : t;
}

function seatCount(row) {
  const n = Math.floor(Number(row.seats));
  return Number.isFinite(n) && n >= 1 ? n : 1;
}

function normalizeName(value) {
  if (typeof value !== 'string') return null;
  const name = value.replace(/[\u0000-\u001f\u007f<>]/g, ' ').replace(/\s+/g, ' ').trim();
  return name ? name.slice(0, 40) : null;
}

function activeDevices(entries, now) {
  const cutoff = now.getTime() - STALE_DAYS * DAY_MS;
  return entries.filter((e) => e.kind === 'device' && !e.deactivated_at && time(e.last_seen) >= cutoff);
}

function fail(status, reason, message) {
  return { status: status, response: { ok: false, reason: reason, message: message }, devices: null };
}

// `input.row` is the row the lookup found (or `{}`), `input.body` the parsed
// request. Updates `input.limits`; otherwise pure.
function decide(input) {
  const row = input.row || {};
  const body = input.body || {};
  const now = input.now || new Date();
  const ip = clientIp(input.headers);

  if (rateLimited(input.limits, 'ip:' + ip, RATE_PER_IP, now)) {
    return fail(429, 'rate_limited', 'Too many requests. Try again in an hour.');
  }

  const by = lookupOf(body).by;
  const authorised = !!row.license_key && (
    by === 'key'
      ? String(body.license).trim().toLowerCase() === String(row.license_key).toLowerCase()
      : by === 'id' && verifyToken(body.token, row, now));
  if (!authorised) {
    return by === 'id'
      ? fail(401, 'link_expired', 'This link is no longer valid. Request a new one.')
      : fail(401, 'unknown_key', 'No licence with this key.');
  }
  if (rateLimited(input.limits, 'key:' + row.license_key, RATE_PER_KEY, now)) {
    return fail(429, 'rate_limited', 'Too many requests. Try again in an hour.');
  }

  const entries = parseDevices(row.devices);
  const action = String(body.action || 'list');
  let changed = false;

  if (action === 'deactivate' || action === 'rename') {
    const target = entries.find((e) => e.kind === 'device' && e.id === body.target && !e.deactivated_at);
    if (!target) return fail(404, 'unknown_device', 'No such device on this licence.');
    if (action === 'deactivate') {
      target.deactivated_at = now.toISOString();
    } else {
      const name = normalizeName(body.name);
      if (!name) return fail(400, 'bad_name', 'Give the device a name.');
      target.name = name;
    }
    changed = true;
  } else if (action !== 'list') {
    return fail(400, 'bad_action', 'Unknown action.');
  }

  const current = typeof body.device === 'string' ? body.device : null;
  const list = activeDevices(entries, now)
    .sort((a, b) => time(b.last_seen) - time(a.last_seen))
    .map((e) => ({
      id: e.id,
      name: e.name || null,
      platform: e.platform || null,
      first_seen: e.first_seen || null,
      last_seen: e.last_seen || null,
      current: current !== null && e.id === current,
    }));

  return {
    status: 200,
    response: {
      ok: true,
      plan: row.plan || 'pro',
      device_limit: seatCount(row) * DEVICES_PER_SEAT,
      devices_used: list.length,
      devices: list,
    },
    devices: changed ? entries : null,
  };
}

// --- n8n Code node entry point -------------------------------------------
// The same file backs two nodes. Straight after the webhook ("Devices
// lookup") it only says which row to fetch; after the fetch ("Devices
// decide") it answers. A webhook item carries `headers`, a row never does.
if (typeof $input !== 'undefined' && ($input.first().json || {}).headers) {
  const lookup = lookupOf(parseBody($input.first().json.body));
  return [{ json: { by: lookup.by, value: lookup.value } }];
}
if (typeof $input !== 'undefined') {
  const hook = $('Devices').first().json || {};
  const row = $input.first().json || {};
  const store = $getWorkflowStaticData('global');
  if (!store.devicesLimits) store.devicesLimits = {};
  const out = decide({
    row: row,
    body: parseBody(hook.body),
    headers: hook.headers || {},
    limits: store.devicesLimits,
  });
  return [{
    json: {
      status: out.status,
      response: out.response,
      write: !!out.devices,
      row_id: row.id === undefined ? null : row.id,
      devices: out.devices ? JSON.stringify(out.devices) : null,
    },
  }];
}

module.exports = {
  decide,
  sha256,
  utf8,
  hmacSha256Hex,
  signToken,
  parseToken,
  verifyToken,
  parseBody,
  lookupOf,
  LINK_TTL_MS,
};
