// Device check for `GET /webhook/wsl-manager/validate`.
//
// This file is the body of the "Seat check" Code node in
// wsl-manager-licensing.workflow.json, verbatim — seat_check_test.js fails if
// the two drift. It also loads as a CommonJS module so the decision logic can
// be tested with plain `node --test`.
//
// A key may be active on DEVICES_PER_SEAT devices per seat (3 for Pro). A
// device the row already knows always gets in; a new one gets in while there
// is room, and is refused with `device_limit` once there is not — nothing is
// displaced. Room is made by deactivating a device (in the app, or on the
// web page the licence email links to; see devices.js), or by a device going
// unseen for STALE_DAYS, which frees it on its own.
//
// Grandfathering falls out of the same rule: a key that already had more
// devices than the limit when this shipped keeps every one of them, and only
// a new device is refused.
//
// The app names the device with `device=<sha256 hex>` (a salted hash of a
// random install id, nothing about the hardware or the person) and says
// whether the user typed the key in (`action=activate`) or the app is
// re-checking (`action=revalidate`). `platform` and `name` label the device
// for the device list; `previous` is the id an older build sent, so the row
// keeps one entry for the install instead of two. A request carrying no
// device is an app that predates device ids: it stays valid exactly as
// before, and only its address is noted.

// Devices each seat may be active on.
const DEVICES_PER_SEAT = 3;

// A device unseen for this long has gone: its slot is free again, and the
// entry is dropped. The app re-checks weekly, so anything alive is seen well
// inside this window.
const STALE_DAYS = 180;

// Caps so the `devices` column cannot grow without bound.
const MAX_LEGACY_ENTRIES = 20;
const MAX_ENTRIES = 50;

// Requests per hour. Generous: the app asks at start and then weekly, so
// these only bite on something hammering the endpoint.
const RATE_PER_KEY = 60;
const RATE_PER_IP = 120;
const RATE_WINDOW_MS = 60 * 60 * 1000;

const DAY_MS = 24 * 60 * 60 * 1000;

const PLATFORMS = ['windows', 'macos', 'linux'];

function parseDevices(raw) {
  if (Array.isArray(raw)) return raw.filter((d) => d && typeof d.id === 'string');
  if (typeof raw !== 'string' || !raw.trim()) return [];
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed)
      ? parsed.filter((d) => d && typeof d.id === 'string')
      : [];
  } catch (e) {
    return [];
  }
}

function clientIp(headers) {
  const h = headers || {};
  const forwarded = String(h['x-forwarded-for'] || '').split(',')[0].trim();
  return String(h['cf-connecting-ip'] || h['x-real-ip'] || forwarded || 'unknown');
}

// Whatever the app sends, stored as at most 64 safe characters.
function normalizeDeviceId(value) {
  if (typeof value !== 'string') return null;
  const id = value.trim();
  if (!id || id.length > 64 || !/^[A-Za-z0-9._:-]+$/.test(id)) return null;
  return id;
}

function normalizePlatform(value) {
  const p = String(value || '').trim().toLowerCase();
  return PLATFORMS.includes(p) ? p : null;
}

// A label for the device list: printable, single line, at most 40 characters.
function normalizeName(value) {
  if (typeof value !== 'string') return null;
  const name = value.replace(/[\u0000-\u001f\u007f<>]/g, ' ').replace(/\s+/g, ' ').trim();
  return name ? name.slice(0, 40) : null;
}

function seatCount(row) {
  const n = Math.floor(Number(row.seats));
  return Number.isFinite(n) && n >= 1 ? n : 1;
}

function deviceLimit(row) {
  return seatCount(row) * DEVICES_PER_SEAT;
}

function isActive(row) {
  return row.active === true || row.active === 'true';
}

// Mirrors the old validator: a missing or unreadable date reads as expired,
// never as "never expires".
function isExpired(row, now) {
  const exp = Date.parse(row.expires);
  return Number.isNaN(exp) || now.getTime() >= exp;
}

function time(value) {
  const t = Date.parse(value);
  return Number.isNaN(t) ? 0 : t;
}

function isFresh(entry, now) {
  return time(entry.last_seen) >= now.getTime() - STALE_DAYS * DAY_MS;
}

// The devices that count against the limit: seen recently, not deactivated.
function activeDevices(entries, now) {
  return entries.filter((e) => e.kind === 'device' && !e.deactivated_at && isFresh(e, now));
}

function prune(entries, now) {
  const byRecency = (a, b) => time(b.last_seen) - time(a.last_seen);
  const devices = entries
    .filter((e) => e.kind === 'device' && isFresh(e, now))
    .sort(byRecency);
  const legacy = entries
    .filter((e) => e.kind !== 'device' && isFresh(e, now))
    .sort(byRecency)
    .slice(0, MAX_LEGACY_ENTRIES);
  // Over the cap, deactivated entries go first, then the least recently seen.
  const kept = devices.filter((e) => !e.deactivated_at)
    .concat(devices.filter((e) => e.deactivated_at))
    .slice(0, MAX_ENTRIES - legacy.length);
  return kept.concat(legacy);
}

// Fixed-window counters in the workflow's static data. Returns false when
// `bucket` has had `limit` hits in the current window. Old windows are
// dropped as they are passed, so the object stays small.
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

function validResponse(row, extra) {
  return Object.assign({
    valid: true,
    plan: row.plan || 'pro',
    expires_at: row.expires || null,
    is_trial: row.is_trial === true || row.is_trial === 'true',
    seats: seatCount(row),
    email: typeof row.email === 'string' ? row.email : null,
  }, extra);
}

function invalid(reason, message, extra) {
  return {
    valid: false,
    reason: reason,
    response: Object.assign({ valid: false, reason: reason, message: message }, extra),
    devices: null,
  };
}

// Pure but for `input.limits`, the rate-limit counters, which it updates.
// `devices` in the result is the new value for the row's `devices` column,
// or null when nothing needs writing.
function decide(input) {
  const row = input.row || {};
  const query = input.query || {};
  const headers = input.headers || {};
  const now = input.now || new Date();
  const nowIso = now.toISOString();
  const ip = clientIp(headers);

  // Counted before the key is looked at, so guessing keys is limited too.
  if (rateLimited(input.limits, 'ip:' + ip, RATE_PER_IP, now)) {
    return invalid('rate_limited', 'Too many requests. Try again in an hour.');
  }
  if (!row.license_key) {
    return invalid('unknown_key', 'No licence with this key.');
  }
  if (rateLimited(input.limits, 'key:' + row.license_key, RATE_PER_KEY, now)) {
    return invalid('rate_limited', 'Too many requests. Try again in an hour.');
  }
  if (!isActive(row)) {
    return invalid('inactive', 'This licence has been deactivated.');
  }
  if (isExpired(row, now)) {
    return invalid('expired', 'This licence has expired.');
  }

  const limit = deviceLimit(row);
  const entries = parseDevices(row.devices);
  const ua = String(headers['user-agent'] || '');
  const deviceId = normalizeDeviceId(query.device);

  if (!deviceId) {
    // Pre-device-id app: valid as always; note where the request came from.
    const id = 'ip:' + ip;
    let entry = entries.find((e) => e.id === id);
    if (!entry) {
      entry = { id: id, kind: 'legacy', first_seen: nowIso, hits: 0 };
      entries.push(entry);
    }
    entry.kind = 'legacy';
    entry.ip = ip;
    entry.ua = ua;
    entry.last_seen = nowIso;
    entry.hits = (Number(entry.hits) || 0) + 1;
    return {
      valid: true,
      reason: 'legacy',
      response: validResponse(row, {
        devices_used: activeDevices(entries, now).length,
        device_limit: limit,
        enforced: false,
      }),
      devices: prune(entries, now),
    };
  }

  // An install that used to send its raw id now sends a hash of it. Carry
  // the old entry over rather than counting the install twice.
  const previous = normalizeDeviceId(query.previous);
  if (previous && previous !== deviceId
      && !entries.some((e) => e.kind === 'device' && e.id === deviceId)) {
    const old = entries.find((e) => e.kind === 'device' && e.id === previous);
    if (old) old.id = deviceId;
  }

  let entry = entries.find((e) => e.kind === 'device' && e.id === deviceId);
  const action = query.action === 'revalidate' ? 'revalidate' : 'activate';

  if (entry && entry.deactivated_at && action === 'revalidate') {
    // Removed from the device list. Not re-admitted behind the user's back:
    // they have to enter the key again, which is an activation.
    return invalid('deactivated',
      'This device was removed from the licence. Enter the key again to use it here.',
      { devices_used: activeDevices(entries, now).length, device_limit: limit });
  }

  // A stale entry left the active set on its own; coming back, it is a new
  // device as far as the limit goes.
  const counted = entry && !entry.deactivated_at && isFresh(entry, now);
  if (!counted) {
    const used = activeDevices(entries, now).length;
    if (used >= limit) {
      return invalid('device_limit',
        `This licence is already active on ${used} devices, the most it allows. `
          + 'Deactivate one in the app or at wslmanager.com/devices to use it here.',
        { devices_used: used, device_limit: limit });
    }
  }

  // Device entries carry the hashed id, a coarse platform, a label and
  // timestamps: no address, no user agent. The row should not become a log
  // of where people were.
  if (!entry) {
    entry = { id: deviceId, kind: 'device', first_seen: nowIso };
    entries.push(entry);
  }
  if (!counted) {
    entry.activated_at = nowIso;
    delete entry.deactivated_at;
  }
  entry.last_seen = nowIso;
  const platform = normalizePlatform(query.platform);
  if (platform) entry.platform = platform;
  // The app's label only fills a blank: a name the user edited stays.
  const name = normalizeName(query.name);
  if (name && !entry.name) entry.name = name;

  return {
    valid: true,
    reason: counted ? 'known' : 'activated',
    response: validResponse(row, {
      devices_used: activeDevices(entries, now).length,
      device_limit: limit,
      device: deviceId,
      enforced: true,
    }),
    devices: prune(entries, now),
  };
}

// --- n8n Code node entry point -------------------------------------------
// Present only inside n8n; under `node` this falls through to the export.
if (typeof $input !== 'undefined') {
  const hook = $('Validate License').first().json || {};
  const row = $input.first().json || {};
  const store = $getWorkflowStaticData('global');
  if (!store.validateLimits) store.validateLimits = {};
  const out = decide({
    row: row,
    query: hook.query || {},
    headers: hook.headers || {},
    limits: store.validateLimits,
  });
  return [{
    json: {
      response: out.response,
      verdict: out.reason,
      write: !!out.devices,
      row_id: row.id === undefined ? null : row.id,
      devices: out.devices ? JSON.stringify(out.devices) : null,
    },
  }];
}

module.exports = {
  decide,
  parseDevices,
  activeDevices,
  clientIp,
  normalizeDeviceId,
  normalizeName,
  rateLimited,
  deviceLimit,
  DEVICES_PER_SEAT,
  STALE_DAYS,
  MAX_LEGACY_ENTRIES,
  MAX_ENTRIES,
  RATE_PER_KEY,
  RATE_PER_IP,
};
