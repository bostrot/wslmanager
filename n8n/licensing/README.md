# Licensing workflow

`wsl-manager-licensing.workflow.json` is the export of the **WSL Manager
Licensing** workflow on n8n. It issues keys from Stripe events, answers the
app's AI queries, and — the part kept under test here — validates licence keys
at `GET /webhook/wsl-manager/validate`.

Import it in n8n with **Workflows → … → Import from File** (or `PUT
/api/v1/workflows/<id>` with `name`, `nodes`, `connections`, `settings`), then
activate it. It needs a `devices` string column on the `wsl-manager-licenses`
data table.

## Three devices per seat

A licence has `seats` (1 for Pro, the purchased quantity for Commercial and
Team), and each seat may be active on **three devices**. Nothing is ever
displaced: a device already on the list always gets in, a new one gets in
while there is room, and at the limit it is refused until the user frees a
slot.

| Request | Outcome |
|---|---|
| `?license=K&device=D&action=activate\|revalidate` | D on the list: `valid: true` (`reason` internally `known`). D new and fewer than `3 × seats` active devices: added, `valid: true`. Otherwise `valid: false, reason: "device_limit"`, and D is not written down. |
| … `&action=revalidate` from a device that was deactivated | `valid: false, reason: "deactivated"`. Entering the key again (`activate`) re-admits it if there is room. |
| … `&previous=P` | The install used to send `P`; that entry is renamed to `D` (same `first_seen`) so one install never counts twice. |
| `?license=K` (no device) | Behaves exactly as before device ids existed: `valid: true`, nothing enforced, the caller's address noted as `ip:…`. |

`platform` (`windows`/`macos`/`linux`) and `name` label the entry; the name
only fills a blank, so a name the user edited stays. `device` is at most 64
characters of `[A-Za-z0-9._:-]` — the app sends a salted SHA-256 hex.

A device unseen for 180 days no longer counts and is pruned. Keys that were
already over the limit when this shipped keep every device they had and only
refuse new ones (on 2026-12-01 there were none). Requests are limited to 60
an hour per key and 120 per address (`reason: "rate_limited"`, which the app
treats like being offline, never as a rejection); the counters live in the
workflow's static data.

```json
{ "valid": true, "plan": "pro", "expires_at": "2099-12-31T00:00:00.000Z",
  "is_trial": false, "seats": 1, "email": "…", "devices_used": 2,
  "device_limit": 3, "device": "D", "enforced": true }

{ "valid": false, "reason": "device_limit", "devices_used": 3,
  "device_limit": 3, "message": "This licence is already active on 3 devices…" }
```

Other `reason` values: `unknown_key`, `inactive`, `expired`.

## Managing devices

`POST /webhook/wsl-manager/devices` lists, deactivates and renames a key's
devices (`{action: "list" | "deactivate" | "rename", target, name}`). The app
authenticates with the key itself (`{license, device}` — `device` marks the
current one). The web page at `wslmanager.com/devices/?t=…` uses a token:
`<row id>.<expiry, 0 = never>.<HMAC-SHA256(licence key, "wslm-devices:<id>.<exp>")[:32]>`.
It reveals nothing about the key, cannot be made without it, and dies when the
key is replaced. The licence email carries a permanent one (no more powerful
than the key printed beside it); `POST /webhook/wsl-manager/devices/link`
(`{email}`) mails a one-hour one to the address on file, always answering
`{ok: true}` so it cannot tell anyone who bought. Three requests an hour per
address, ten per sender. Bodies may be posted as `text/plain` so the page
stays a CORS simple request.

The Code nodes cannot `require('crypto')` on this n8n, so `devices.js`,
`request_link.js` and `../checkout/compose_email.js` each carry a small
SHA-256; `devices_test.js` checks them against `node:crypto` and each other.

## Files

| File | What |
|---|---|
| `seat_check.js` | The "Seat check" Code node, verbatim. Pure `decide()` plus a thin n8n wrapper. |
| `seat_check_test.js` | The table above: the limit, deactivation, ageing, grandfathering, the id migration, rate limits, hostile input, and that the export embeds `seat_check.js` unchanged. |
| `devices.js` | The "Devices lookup" and "Devices decide" Code nodes (one file, two entry points). |
| `request_link.js` | The "Link request" and "Compose link email" Code nodes. |
| `devices_test.js` | Tokens, the device list, the link email, and the wiring of both endpoints. |

Run them with `node --test n8n/licensing/*_test.js n8n/checkout/*_test.js`.
| `wsl-manager-licensing.workflow.json` | The export. Regenerate the Code node from `seat_check.js` when the logic changes — the test fails if they drift. |

## Branches

```
Validate License (webhook)
  → Find licence (data table get by lower-cased key, always outputs one item)
  → Seat check (Code: decide(), see above)
  → Respond verdict (JSON from Seat check)
  → Devices changed? → Store devices (data table update `devices` by row id)
```

```
Devices (webhook, POST)
  → Devices lookup (which row: by key or by token's row id)
  → By key? → Find by key | Find by id
  → Devices decide → Respond devices
  → Device list changed → Store device list

Devices link (webhook, POST)
  → Link request (address, rate limits) → Find buyer licences (ilike)
  → Compose link email → Respond link ({ok: true}, always)
  → Send link? → Send link email
```

The Rust licence server (`wslmanager-license`) still carries the old one-seat
rule; port this file to it before pointing the hostname there.

Unknown keys used to end with no Respond node reached, which the app read as
a network error rather than a rejection; `Find licence` now always emits an
item so `Seat check` can answer `unknown_key`.
