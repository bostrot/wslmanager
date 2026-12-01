// "Email me a link" for `POST /webhook/wsl-manager/devices/link`.
//
// This file backs two Code nodes in wsl-manager-licensing.workflow.json,
// verbatim — devices_test.js fails if they drift:
//
//  * "Link request", straight after the webhook: reads the address, applies
//    the rate limits and says which address to look up.
//  * "Compose link email", after the lookup: writes one email to the address
//    on file with a device-management link for each active licence there.
//
// The page always hears `{ok: true}`, whether or not the address bought
// anything, so the form cannot be used to find out who is a customer. The
// link goes to the address on the licence, never to one the request names
// that is not already on it.

const LINK_TTL_MS = 60 * 60 * 1000;
const PAGE = 'https://wslmanager.com/devices/';

const RATE_PER_EMAIL = 3;
const RATE_PER_IP = 10;
const RATE_WINDOW_MS = 60 * 60 * 1000;

// --- SHA-256 / HMAC (same as devices.js) ------------------------------------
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

function signToken(rowId, licenseKey, expiresAtSec) {
  const exp = Math.max(0, Math.floor(Number(expiresAtSec) || 0));
  const body = `${rowId}.${exp}`;
  const sig = hmacSha256Hex(String(licenseKey).toLowerCase(), `wslm-devices:${body}`).slice(0, 32);
  return `${body}.${sig}`;
}

// --- Request ----------------------------------------------------------------

function parseBody(raw) {
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) {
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

function normalizeEmail(value) {
  const email = String(value || '').trim().toLowerCase();
  return email.length <= 254 && /^[^\s@<>"%]+@[^\s@<>"%]+\.[^\s@<>"%]+$/.test(email) ? email : null;
}

// What to look up, or `{email: null}` when nothing should be. The lookup is a
// case-insensitive `ilike` with no wildcard; `%` is refused outright, and a
// `_` (legal in an address, a wildcard to `ilike`) can only widen the lookup,
// which compose() narrows back to the exact address.
function request(input) {
  const now = input.now || new Date();
  const body = input.body || {};
  const email = normalizeEmail(body.email);
  if (rateLimited(input.limits, 'ip:' + clientIp(input.headers), RATE_PER_IP, now)) {
    return { email: null, pattern: null, reason: 'rate_limited' };
  }
  if (!email) return { email: null, pattern: null, reason: 'bad_email' };
  if (rateLimited(input.limits, 'email:' + email, RATE_PER_EMAIL, now)) {
    return { email: null, pattern: null, reason: 'rate_limited' };
  }
  return { email: email, pattern: email, reason: 'ok' };
}

function isUsable(row, now) {
  if (!row || !row.license_key || !row.email) return false;
  if (!(row.active === true || row.active === 'true')) return false;
  const exp = Date.parse(row.expires);
  return !Number.isNaN(exp) && now.getTime() < exp;
}

function productOf(plan) {
  if (plan === 'commercial') return 'WSL Manager Commercial';
  if (plan === 'team') return 'WSL Manager Team';
  return 'WSL Manager Pro';
}

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
}[c]));

// One email listing a link per usable licence on that address, or
// `{send: false}` when there is nothing to send.
function compose(input) {
  const now = input.now || new Date();
  const email = input.email;
  if (!email) return { send: false };
  const rows = (input.rows || []).filter((r) => isUsable(r, now)
    && String(r.email).trim().toLowerCase() === email);
  if (!rows.length) return { send: false };

  const exp = Math.floor((now.getTime() + LINK_TTL_MS) / 1000);
  const links = rows.map((r) => ({
    product: productOf(r.plan),
    hint: String(r.license_key).toUpperCase().slice(0, 10),
    url: `${PAGE}?t=${encodeURIComponent(signToken(r.id, r.license_key, exp))}`,
  }));

  const text = [
    'Hi,',
    '',
    'here is the link to manage the devices your WSL Manager licence is active on. It works for one hour.',
    '',
    ...links.map((l) => `${l.product} (${l.hint}…): ${l.url}`),
    '',
    'If you did not ask for this, you can ignore this email; nothing changes until someone opens the link.',
    '',
    'Eric',
  ].join('\n');

  const html = `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>Manage your WSL Manager devices</title></head>
<body style="margin:0;padding:24px;background:#f3f4f6;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#111827;">
  <div style="max-width:560px;margin:0 auto;background:#ffffff;border:1px solid #e5e7eb;border-radius:16px;padding:28px 32px;">
    <h1 style="margin:0;font-size:22px;font-weight:600;">Manage your devices</h1>
    <p style="font-size:15px;line-height:1.6;color:#4b5563;">Here is the link to manage the devices your WSL Manager licence is active on. It works for one hour.</p>
    ${links.map((l) => `<p style="margin:18px 0;"><a href="${esc(l.url)}" style="display:inline-block;background:#2563eb;color:#ffffff;text-decoration:none;font-weight:600;padding:10px 18px;border-radius:8px;">Manage devices</a><br><span style="font-size:13px;color:#6b7280;">${esc(l.product)} &middot; ${esc(l.hint)}&hellip;</span></p>`).join('\n    ')}
    <p style="font-size:13px;line-height:1.6;color:#6b7280;">If you did not ask for this, you can ignore this email; nothing changes until someone opens the link.</p>
  </div>
</body></html>`;

  return {
    send: true,
    to: rows[0].email,
    subject: 'Manage your WSL Manager devices',
    text: text,
    html: html,
  };
}

// --- n8n Code node entry point -------------------------------------------
// "Link request" sees the webhook item (it carries `headers`); "Compose link
// email" sees the rows the lookup found.
if (typeof $input !== 'undefined' && ($input.first().json || {}).headers) {
  const hook = $input.first().json;
  const store = $getWorkflowStaticData('global');
  if (!store.linkLimits) store.linkLimits = {};
  const out = request({ body: parseBody(hook.body), headers: hook.headers, limits: store.linkLimits });
  // An address that cannot match anything still goes through the lookup, so
  // the answer takes the same path either way.
  return [{ json: { email: out.email, pattern: out.pattern || 'nobody@invalid.invalid', reason: out.reason } }];
}
if (typeof $input !== 'undefined') {
  const req = $('Link request').first().json || {};
  const rows = $input.all().map((i) => i.json);
  return [{ json: compose({ email: req.email, rows: rows }) }];
}

module.exports = {
  request,
  compose,
  normalizeEmail,
  signToken,
  hmacSha256Hex,
  LINK_TTL_MS,
  RATE_PER_EMAIL,
  RATE_PER_IP,
};
