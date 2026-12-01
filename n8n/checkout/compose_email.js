// Writes the licence email. Everything comes from Build licence, which read
// the re-fetched, verified Stripe session; Save licence has just stored the
// same row. Plain HTML with inline styles so every mail client renders it.
//
// The "Manage your devices" link carries a token signed with the licence key
// (the same format ../licensing/devices.js verifies), naming the row Save
// licence just wrote. It does not expire: it can do no more than the key
// printed above it. Without a row id the link goes to the page's "email me a
// link" form instead.
// --- SHA-256 / HMAC (same as ../licensing/devices.js) ------------------------------------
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

function compose(licence, rowId) {
const key = String(licence.license_key || '').toUpperCase();
const commercial = licence.plan === 'commercial';
const team = licence.plan === 'team';
const seats = Number(licence.seats) || 1;
const to = String(licence.email || '').trim();
const sessionId = String(licence.session_id || '');

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
}[c]));

const product = commercial
  ? 'WSL Manager Commercial'
  : team
    ? 'WSL Manager Team'
    : 'WSL Manager Pro';
// A Team licence runs for the year that was billed; say until when.
const until = team && licence.expires && !Number.isNaN(new Date(licence.expires).getTime())
  ? new Date(licence.expires).toISOString().slice(0, 10)
  : '';
const seatText = seats === 1 ? '1 seat' : `${seats} seats`;
const licencePage = `https://wslmanager.com/buy/success/?session_id=${encodeURIComponent(sessionId)}`;
const devicesPage = rowId !== undefined && rowId !== null && String(rowId) !== '' && licence.license_key
  ? `https://wslmanager.com/devices/?t=${encodeURIComponent(signToken(rowId, licence.license_key, 0))}`
  : 'https://wslmanager.com/devices/';

const intro = commercial
  ? `Thank you for buying a commercial licence for WSL Manager — ${seatText}, perpetual, no renewal. Share the key below with your team; each person pastes it into their own install, and each seat works on up to three devices.`
  : team
    ? `Thank you for choosing the WSL Manager Team plan — ${seatText}, renewing every year${until ? ` (the current period runs until ${until})` : ''}. Share the key below with your team; each person pastes it into their own install, and each seat works on up to three devices.`
    : 'Thank you for buying WSL Manager Pro. Your licence is perpetual and works on up to three of your devices at once. Here is your key:';

const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Your ${esc(product)} licence key</title>
</head>
<body style="margin:0;padding:0;background:#f3f4f6;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#111827;">
  <div style="display:none;max-height:0;overflow:hidden;">Your ${esc(product)} licence key is inside.</div>
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:#f3f4f6;padding:32px 16px;">
    <tr><td align="center">
      <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:560px;background:#ffffff;border-radius:16px;border:1px solid #e5e7eb;overflow:hidden;">
        <tr><td style="padding:28px 32px 0 32px;">
          <table role="presentation" cellspacing="0" cellpadding="0"><tr>
            <td style="vertical-align:middle;"><img src="https://wslmanager.com/img/logo.png" width="40" height="40" alt="" style="display:block;border-radius:10px;"></td>
            <td style="vertical-align:middle;padding-left:12px;font-size:18px;font-weight:600;color:#111827;">WSL Manager</td>
          </tr></table>
        </td></tr>
        <tr><td style="padding:28px 32px 0 32px;">
          <h1 style="margin:0;font-size:26px;line-height:1.25;font-weight:600;letter-spacing:-0.01em;color:#111827;">You&rsquo;re all set</h1>
          <p style="margin:14px 0 0 0;font-size:16px;line-height:1.6;color:#4b5563;">${esc(intro)}</p>
        </td></tr>
        <tr><td style="padding:24px 32px 0 32px;">
          <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:#f9fafb;border:1px solid #e5e7eb;border-radius:12px;">
            <tr><td style="padding:18px 20px;">
              <p style="margin:0 0 8px 0;font-size:11px;font-weight:600;letter-spacing:0.08em;text-transform:uppercase;color:#6b7280;">Your licence key</p>
              <p style="margin:0;font-family:SFMono-Regular,Menlo,Consolas,'Liberation Mono',monospace;font-size:18px;line-height:1.5;letter-spacing:0.02em;color:#111827;word-break:break-all;">${esc(key)}</p>
            </td></tr>
          </table>
        </td></tr>
        <tr><td style="padding:24px 32px 0 32px;">
          <p style="margin:0 0 10px 0;font-size:15px;font-weight:600;color:#111827;">How to activate</p>
          <ol style="margin:0;padding-left:20px;font-size:15px;line-height:1.7;color:#4b5563;">
            <li>Open WSL Manager on Windows or macOS.</li>
            <li>Go to <strong style="color:#111827;">Upgrade to Pro</strong> in the sidebar.</li>
            <li>Paste the key and press <strong style="color:#111827;">Activate</strong>.</li>
          </ol>
          <p style="margin:14px 0 0 0;font-size:14px;line-height:1.6;color:#6b7280;">Bought on your Mac? Your <a href="${licencePage}" style="color:#0891b2;text-decoration:none;font-weight:600;">licence page</a> has an <em>Activate in WSL Manager</em> button that hands the key to the app for you.</p>
          <p style="margin:14px 0 0 0;font-size:14px;line-height:1.6;color:#6b7280;">New computer? <a href="${devicesPage}" style="color:#0891b2;text-decoration:none;font-weight:600;">Manage your devices</a> to free a slot from one you no longer use — or do it in the app.</p>
        </td></tr>
        <tr><td style="padding:28px 32px 0 32px;">
          <table role="presentation" cellspacing="0" cellpadding="0"><tr>
            <td style="background:#06b6d4;border-radius:10px;">
              <a href="${licencePage}" style="display:inline-block;padding:12px 22px;font-size:15px;font-weight:600;color:#ffffff;text-decoration:none;">Open your licence page</a>
            </td>
          </tr></table>
        </td></tr>
        <tr><td style="padding:28px 32px 28px 32px;">
          <p style="margin:0;font-size:13px;line-height:1.6;color:#6b7280;">Keep this email — it is your proof of purchase. Questions, more seats, or a lost key: reply to this email or write to <a href="mailto:license@bostrot.com" style="color:#0891b2;text-decoration:none;">license@bostrot.com</a>.</p>
        </td></tr>
      </table>
      <p style="margin:18px 0 0 0;font-size:12px;line-height:1.6;color:#9ca3af;">Sent by Eric Trenkel &middot; WSL Manager &middot; <a href="https://wslmanager.com" style="color:#9ca3af;text-decoration:none;">wslmanager.com</a></p>
    </td></tr>
  </table>
</body>
</html>`;

const text = [
  `Thank you for buying ${product}${commercial ? ` (${seatText})` : ''}${team ? ` (${seatText}, renews yearly${until ? `, current period until ${until}` : ''})` : ''}.`,
  '',
  `Your licence key: ${key}`,
  '',
  'How to activate: open WSL Manager, go to "Upgrade to Pro" in the sidebar, paste the key and press Activate.',
  `Your licence page: ${licencePage}`,
  `Manage your devices: ${devicesPage}`,
  '',
  'Keep this email as your proof of purchase. Questions or a lost key: license@bostrot.com',
].join('\n');

return {
  to,
  subject: `Your ${product} licence key`,
  html,
  text,
  // Nothing to send to; the row is saved and the licence page still works.
  skip: !to || licence.resent === true,
};
}

// --- n8n Code node entry point -------------------------------------------
// Present only inside n8n; under `node` this falls through to the export.
if (typeof $input !== 'undefined') {
  // Save licence's output is the stored row, which carries its id.
  return [{ json: compose($('Build licence').item.json, ($input.item.json || {}).id) }];
}

module.exports = { compose, signToken };
