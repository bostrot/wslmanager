#!/usr/bin/env bash
# Publishes an MSIX to the Microsoft Store through the legacy submission API,
# and refuses whenever that API cannot carry the app's pricing unchanged.
#
# The API (manage.devcenter.microsoft.com/v1.0) predates Partner Center's
# market groups. For an app priced by market groups it returns
# `pricing.priceId: "Base"` and no market overrides — not "tier not set", but
# "this model cannot express what Partner Center holds". The whole object has
# to go back on PUT ("Pricing data was not provided" otherwise), and a PUT
# that carries "Base" is rejected. On 2026-09-07 this script answered that by
# deleting priceId and sending the rest; the API accepted a pricing object
# with no base tier and no overrides and published WSL Manager as FREE in all
# 240 markets, every market group gone (2.0.1 submission …31420, then 2.0.2
# as Submission 72). The comment that used to sit here — "the prices already
# sit on it server-side and stay exactly as they were" — was wrong.
#
# So: when the clone comes back with "Base", stop. The package then has to be
# updated by hand in Partner Center, where the pricing is left alone. When the
# clone carries a real tier, the object round-trips and publishing is safe.
#
# It also no longer deletes a pending submission it finds. On 2026-09-08 the
# one it deleted was the previous release, still in certification.
#
# The way out, documented by Microsoft only between the lines: the API does
# accept a base tier and per-market tiers *stated in its own terms*
# (priceId "Tier1012".."Tier1424" for the advanced model). With PRICING_FILE
# set, store/pricing.json is written into the clone (scripts/store_pricing.jq)
# instead of echoing what the API could not read, so the round trip is
# deterministic and the prices live in git. DRY_RUN=1 proves that without
# risk: it creates a submission, PUTs, reads the submission back, reports
# what the API stored against what was sent, and deletes the submission —
# nothing is uploaded and nothing is committed. Run it after any pricing
# change and before trusting a release to it.
#
# A pending submission is never deleted (see below), but it no longer simply
# stops the run either — v2.6.1 never reached the Store because one did
# (2026-11-19), and nothing ran the publish again. What happens instead
# depends on its status:
#   PendingCommit   an uncommitted draft, typically a listing edit made in
#                   Partner Center. It is adopted: its packages are swapped
#                   for this one and it is committed. Everything else on it
#                   (listings, notes) rides along untouched.
#   in flight       committed and somewhere between pre-processing and
#                   release. The API cannot cancel it, so the run ends green
#                   as "deferred" with a warning; the workflow's daily
#                   catch-up publishes once it has cleared.
#   anything else   a failed submission somebody has to look at. Refused.
# A draft started in the Partner Center UI reports PendingCommit like any
# other, but the API refuses to write to it: the PUT answers 409 InvalidState,
# "Cannot update the submission because it is in the state 'None'" (2.7.0,
# 2026-11-29). That draft, and only that one, is deleted and replaced by a
# fresh clone of the live submission — after re-reading it to make sure it is
# still the same uncommitted draft. Its JSON is saved to DRAFT_BACKUP_DIR
# first, since whatever was edited on it does not carry over.
# And when the Store already carries this version (live, or in flight) the
# run is a no-op, so running it again — by hand or from the daily catch-up —
# never produces a second submission.
#
# Outcome: printed, and when run under GitHub Actions also written as the
# step output `result` (published, adopted, replaced, deferred,
# already-submitted, up-to-date, dry-run) and to the job summary.
#
# Required environment:
#   STORE_TENANT_ID  STORE_CLIENT_ID  STORE_CLIENT_SECRET  STORE_APP_ID
# Optional environment:
#   PRICING_FILE  path to a pricing file (see store/pricing.json); without it
#                 the clone's pricing must round-trip on its own (see above)
#   DRY_RUN=1     create, PUT, read back, report, delete; never upload/commit
#   DRAFT_BACKUP_DIR  where to save a UI-made draft before it is replaced
#   STORE_COMMIT_WAIT  seconds to wait for a commit to be processed
#                 (default 900); STORE_POLL_SECONDS between reads (15)
#   RELEASE_NOTES_FILE  "What's new" per listing language (see
#                 store/release-notes.json). Written into every listing the
#                 submission has, but only when its version is the one
#                 being published; otherwise the clone's notes stay
# Argument:
#   $1  path to the .msix to publish (its manifest version is what is
#       compared against the Store's; nothing is uploaded in a dry run)
set -euo pipefail

MSIX_PATH="${1:?usage: publish_store.sh <path-to-msix>}"
[ -f "$MSIX_PATH" ] || { echo "No such package: $MSIX_PATH" >&2; exit 1; }

for var in STORE_TENANT_ID STORE_CLIENT_ID STORE_CLIENT_SECRET STORE_APP_ID; do
  [ -n "${!var:-}" ] || { echo "$var is not set" >&2; exit 1; }
done

API="https://manage.devcenter.microsoft.com/v1.0/my/applications"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# curl wrapper that keeps the body and the status code apart, so a failure
# reports what the API actually said instead of an empty string.
request() {
  local method="$1" url="$2" body="${3:-}"
  local args=(-sS -X "$method" -H "Authorization: Bearer $TOKEN"
              -o "$WORK/body" -w '%{http_code}')
  if [ -n "$body" ]; then
    args+=(-H "Content-Type: application/json" -d "$body")
  else
    args+=(-H "Content-Length: 0")
  fi
  local code
  code=$(curl "${args[@]}" "$url")
  echo "$code" > "$WORK/code"
  cat "$WORK/body"
  [[ "$code" =~ ^2 ]] || {
    # Callers that only want the status discard stdout, so the API's own
    # explanation has to reach the log by another route.
    echo "$method $url -> HTTP $code" >&2
    cat "$WORK/body" >&2; echo >&2
    return 1
  }
}

echo "Authenticating..."
TOKEN=$(curl -sS -X POST "https://login.microsoftonline.com/$STORE_TENANT_ID/oauth2/token" \
  -d grant_type=client_credentials \
  --data-urlencode "client_id=$STORE_CLIENT_ID" \
  --data-urlencode "client_secret=$STORE_CLIENT_SECRET" \
  --data-urlencode "resource=https://manage.devcenter.microsoft.com" \
  | jq -r '.access_token // empty')
[ -n "$TOKEN" ] || { echo "Could not obtain an access token" >&2; exit 1; }

# Ends the run with an outcome a workflow can read. `warn` makes it a yellow
# annotation rather than a plain line, for the outcomes somebody should see.
finish() {
  local result="$1" message="$2" level="${3:-notice}"
  echo "$message"
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    [ "$level" = "warn" ] && echo "::warning title=Microsoft Store::$message"
    [ -n "${GITHUB_OUTPUT:-}" ] && echo "result=$result" >> "$GITHUB_OUTPUT"
    [ -n "${GITHUB_STEP_SUMMARY:-}" ] \
      && printf '### Microsoft Store: %s\n\n%s\n' "$result" "$message" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 0
}

# What the API says is wrong with a submission, one line per error.
status_errors() {
  jq -r '(.statusDetails.errors // [])[] | "  \(.code // "error"): \(.details // "")"'
}

# Highest version among the packages a submission keeps (a package already
# marked PendingDelete is on its way out). Empty when it has none.
package_version() {
  jq -r '[ (.applicationPackages // [])[]
           | select(.fileStatus != "PendingDelete") | .version // empty ]
         | .[]' | sort -V | tail -n 1
}
# version_ge A B: A is B or newer.
version_ge() {
  [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" = "$1" ]
}

# The version this run publishes, from the package's own manifest rather than
# the tag, so the comparison is with what the Store will actually be sent.
VERSION=$(unzip -p "$MSIX_PATH" AppxManifest.xml | tr -d '\r\n' \
  | grep -o '<Identity[^>]*>' | grep -o ' Version="[^"]*"' | head -n 1 | cut -d'"' -f2 || true)
[ -n "$VERSION" ] || { echo "$MSIX_PATH: no Identity Version in AppxManifest.xml" >&2; exit 1; }

APP=$(request GET "$API/$STORE_APP_ID")
LIVE=$(jq -r '.lastPublishedApplicationSubmission.id // empty' <<<"$APP")
PENDING=$(jq -r '.pendingApplicationSubmission.id // empty' <<<"$APP")
SUBMISSIONS_URL="https://partner.microsoft.com/dashboard/products/$STORE_APP_ID/submissions"

LIVE_VERSION=""
[ -z "$LIVE" ] || LIVE_VERSION=$(request GET "$API/$STORE_APP_ID/submissions/$LIVE" | package_version)
echo "Publishing $VERSION; the Store's live version is ${LIVE_VERSION:-<none>}."
# A dry run is about the pricing round trip, which is worth proving whatever
# version is live, so it skips this check and the in-flight one below.
if [ "${DRY_RUN:-0}" != "1" ] && [ -n "$LIVE_VERSION" ] && version_ge "$LIVE_VERSION" "$VERSION"; then
  finish up-to-date "The Store already serves $LIVE_VERSION (submission $LIVE); nothing to publish for $VERSION."
fi

# A pending submission is never ours to remove: it may be the previous
# release still in certification (deleting one lost a release on
# 2026-09-08), or a draft carrying somebody's listing edits.
ADOPTED=""
if [ -n "$PENDING" ]; then
  PENDING_SUBMISSION=$(request GET "$API/$STORE_APP_ID/submissions/$PENDING")
  PENDING_STATUS=$(jq -r '.status // "unknown"' <<<"$PENDING_SUBMISSION")
  PENDING_VERSION=$(package_version <<<"$PENDING_SUBMISSION")
  echo "Submission $PENDING is pending: $PENDING_STATUS, package ${PENDING_VERSION:-<none>}."
  case "$PENDING_STATUS" in
    PendingCommit)
      if [ "${DRY_RUN:-0}" = "1" ]; then
        finish dry-run "DRY RUN: would adopt draft submission $PENDING and swap its packages for $VERSION. Nothing was changed: a dry run never writes to a submission it did not create."
      fi
      ADOPTED="$PENDING"
      SUBMISSION="$PENDING_SUBMISSION"
      ;;
    CommitStarted|PreProcessing|Certification|Release|PendingPublication|Publishing)
      if [ "${DRY_RUN:-0}" = "1" ]; then
        finish dry-run "DRY RUN: not possible while submission $PENDING is $PENDING_STATUS; the API allows one pending submission. Re-run once it has cleared." warn
      fi
      if [ -n "$PENDING_VERSION" ] && version_ge "$PENDING_VERSION" "$VERSION"; then
        finish already-submitted "Submission $PENDING already carries $PENDING_VERSION and is $PENDING_STATUS; nothing to publish for $VERSION. $SUBMISSIONS_URL/$PENDING"
      fi
      # The legacy API has no cancel endpoint, so there is nothing to do but
      # wait; the scheduled run of the workflow picks the release up once
      # this one has cleared.
      finish deferred "Deferred: submission $PENDING (${PENDING_VERSION:-no package}) is $PENDING_STATUS and the API cannot cancel it. $VERSION will be published by the daily catch-up once it clears, or cancel it in Partner Center and re-run. $SUBMISSIONS_URL/$PENDING" warn
      ;;
    *)
      echo "Submission $PENDING is $PENDING_STATUS. Not touching it: look at it in Partner Center, fix or delete it, then re-run." >&2
      status_errors <<<"$PENDING_SUBMISSION" >&2
      echo "$SUBMISSIONS_URL/$PENDING" >&2
      exit 1
      ;;
  esac
fi

# The listings (comma-separated) whose stored What's new is not what BODY
# sent, given the submission as the API returns it.
stale_notes() {
  jq -rn --argjson sent "$(jq -c '.listings // {}' <<<"$BODY")" --argjson stored "$1" '
      [ $sent | to_entries[]
        | .key as $k | .value.baseListing.releaseNotes as $want
        | select($want != null and ($stored.listings[$k].baseListing.releaseNotes // null) != $want)
        | $k ] | join(", ")'
}

# A submission this run made: a failure from here on would strand it as the
# pending one, so the trap removes it.
create_submission() {
  echo "Creating submission..."
  SUBMISSION=$(request POST "$API/$STORE_APP_ID/submissions")
  SUBMISSION_ID=$(jq -r '.id' <<<"$SUBMISSION")
  [ -n "$SUBMISSION_ID" ] && [ "$SUBMISSION_ID" != "null" ] || {
    echo "The API returned no submission id" >&2; exit 1; }
  cleanup_submission() {
    echo "Removing the half-finished submission $SUBMISSION_ID..." >&2
    request DELETE "$API/$STORE_APP_ID/submissions/$SUBMISSION_ID" >/dev/null 2>&1 || true
  }
}

if [ -n "$ADOPTED" ]; then
  echo "Adopting draft submission $ADOPTED..."
  SUBMISSION_ID="$ADOPTED"
  # The draft holds somebody's work, so a failure leaves it where it is
  # (with whatever package state the API recorded) instead of deleting it.
  cleanup_submission() {
    echo "Leaving draft submission $SUBMISSION_ID in place; finish it in Partner Center: $SUBMISSIONS_URL/$SUBMISSION_ID" >&2
  }
else
  create_submission
fi
trap 'cleanup_submission; rm -rf "$WORK"' EXIT

MSIX_NAME="$(basename "$MSIX_PATH")"

# Sets PRICED and BODY from SUBMISSION, and NOTES_SENT when the release
# notes went into the listings.
NOTES_SENT=""
build_body() {
  PRICE_ID=$(jq -r '.pricing.priceId // empty' <<<"$SUBMISSION")
  if [ -n "${PRICING_FILE:-}" ]; then
    # Stated pricing: the file decides, the clone only contributes what the
    # file is silent about (see store_pricing.jq).
    [ -f "$PRICING_FILE" ] || { echo "No such pricing file: $PRICING_FILE" >&2; exit 1; }
    WANT_PRICE_ID=$(jq -r '.priceId // empty' "$PRICING_FILE")
    # "Free" is allowed, and only here: what went wrong in September was a Free
    # nobody asked for, produced by sending a pricing object with no base tier
    # at all. A file that says "Free" in as many words is the opposite of that,
    # and it is how the listing is free on purpose (store/pricing.json says so;
    # the paid tiers wait in store/pricing-paid.json — see
    # doc/microsoft-store-freemium.md). Everything else — "Base", empty,
    # anything unrecognised — is still refused.
    [[ "$WANT_PRICE_ID" =~ ^Tier[0-9]+$ || "$WANT_PRICE_ID" = "Free" ]] \
      || { echo "$PRICING_FILE: priceId must be a Tier id or Free, got \"$WANT_PRICE_ID\"" >&2; exit 1; }
    echo "Pricing from $PRICING_FILE: base $WANT_PRICE_ID, $(jq '.marketSpecificPricings | length' "$PRICING_FILE") market overrides (clone reported \"${PRICE_ID:-<none>}\")."
    PRICED=$(jq --from-file "$(dirname "$0")/store_pricing.jq" \
               --argjson pricing "$(jq -c . "$PRICING_FILE")" <<<"$SUBMISSION")
  else
    # The one check that matters without a file. "Base" means the API could
    # not read the pricing out of Partner Center, so nothing this script sends
    # can put it back; the only pricing a PUT can preserve is one the clone
    # states in full.
    if [ -z "$PRICE_ID" ] || [ "$PRICE_ID" = "Base" ]; then
      cat >&2 <<EOF
Refusing to publish: the submission API reports the base price as "${PRICE_ID:-<none>}".
That is what it returns for a product on "Pricing Version 2" (prices set in the
Partner Center UI), which this API cannot express. Publishing through it would
replace the pricing with Free in every market (as happened on 2026-09-07/08).
Either update the package by hand in Partner Center (pricing stays untouched
there), or state the pricing in store/pricing.json and run with PRICING_FILE
after a green DRY_RUN:
https://partner.microsoft.com/dashboard/products/$STORE_APP_ID/overview
EOF
      exit 1
    fi
    PRICED="$SUBMISSION"
  fi

  if [ "${DRY_RUN:-0}" = "1" ]; then
    # Packages untouched: nothing to upload, so the submission can be deleted
    # cleanly afterwards. Only the pricing goes out.
    echo "DRY RUN: sending pricing (and What's new) only, no package change."
    BODY="$PRICED"
  else
    echo "Replacing the packages with $MSIX_NAME..."
    BODY=$(jq --arg name "$MSIX_NAME" '
      .applicationPackages = (
          [ (.applicationPackages // [])[] | .fileStatus = "PendingDelete" ]
          + [ { fileName: $name,
                fileStatus: "PendingUpload",
                minimumDirectXVersion: "None",
                minimumSystemRam: "None" } ]
        )
    ' <<<"$PRICED")
  fi

  # "What's new" used to be typed into every listing by hand, which a
  # release cannot wait for: the publish runs the moment the release exists.
  # A listing language the file does not name gets its en-us text.
  if [ -n "${RELEASE_NOTES_FILE:-}" ]; then
    [ -f "$RELEASE_NOTES_FILE" ] || { echo "No such release notes file: $RELEASE_NOTES_FILE" >&2; exit 1; }
    NOTES_VERSION=$(jq -r '.version // empty' "$RELEASE_NOTES_FILE")
    if [ "$VERSION" = "$NOTES_VERSION" ] || [ "$VERSION" = "$NOTES_VERSION.0" ]; then
      jq -e '.notes["en-us"] | type == "string" and length > 0' "$RELEASE_NOTES_FILE" >/dev/null \
        || { echo "$RELEASE_NOTES_FILE: notes has no en-us text" >&2; exit 1; }
      echo "What's new from $RELEASE_NOTES_FILE for $(jq -r '.listings // {} | keys | join(", ")' <<<"$BODY")."
      NOTES_SENT=1
      BODY=$(jq --argjson notes "$(jq -c .notes "$RELEASE_NOTES_FILE")" '
        .listings |= ((. // {}) | with_entries(
          .key as $locale
          | .value.baseListing.releaseNotes = ($notes[$locale | ascii_downcase] // $notes["en-us"])))
      ' <<<"$BODY")
    else
      echo "$RELEASE_NOTES_FILE is for ${NOTES_VERSION:-<no version>}, not $VERSION; keeping the listings' own What's new."
    fi
  fi

  # Belt and braces: the pricing block leaves exactly as decided above — the
  # clone's own when there is no file, the file's when there is.
  [ "$(jq -c .pricing <<<"$BODY")" = "$(jq -c .pricing <<<"$PRICED")" ] \
    || { echo "Refusing to send a body whose pricing differs from what was decided" >&2; exit 1; }
}
build_body

# True when the PUT just refused was refused because the submission is a
# draft made in the Partner Center UI, which the API can read but not write.
ui_draft_refused() {
  [ "$(cat "$WORK/code")" = 409 ] \
    && jq -e '.code == "InvalidState"' "$WORK/body" >/dev/null 2>&1 \
    && grep -q "in the state 'None'" "$WORK/body"
}

# Deletes the UI-made draft ADOPTED and continues on a fresh clone. Only an
# uncommitted draft is ever deleted: the app and the draft are read again
# first, and anything other than the same PendingCommit draft stops the run.
replace_ui_draft() {
  local draft="$ADOPTED" app current status
  echo "Draft submission $draft was started in Partner Center and the API cannot update it (state 'None'); replacing it with a fresh submission."
  app=$(request GET "$API/$STORE_APP_ID")
  current=$(jq -r '.pendingApplicationSubmission.id // empty' <<<"$app")
  [ "$current" = "$draft" ] || {
    echo "The pending submission is now ${current:-<none>}, not $draft; not deleting anything. Re-run." >&2; exit 1; }
  current=$(request GET "$API/$STORE_APP_ID/submissions/$draft")
  status=$(jq -r '.status // "unknown"' <<<"$current")
  [ "$status" = PendingCommit ] || {
    echo "Submission $draft is now $status; only an uncommitted draft is ever deleted. Not touching it." >&2; exit 1; }
  if [ -n "${DRAFT_BACKUP_DIR:-}" ]; then
    mkdir -p "$DRAFT_BACKUP_DIR"
    printf '%s\n' "$current" > "$DRAFT_BACKUP_DIR/draft-$draft.json"
    echo "Saved the draft as $DRAFT_BACKUP_DIR/draft-$draft.json."
  fi
  request DELETE "$API/$STORE_APP_ID/submissions/$draft" >/dev/null || {
    echo "Could not delete draft submission $draft; delete it in Partner Center and re-run: $SUBMISSIONS_URL/$draft" >&2; exit 1; }
  REPLACED="$draft"
  ADOPTED=""
  cleanup_submission() { :; }
  create_submission
  build_body
  request PUT "$API/$STORE_APP_ID/submissions/$SUBMISSION_ID" "$BODY" >/dev/null
}

REPLACED=""
if ! request PUT "$API/$STORE_APP_ID/submissions/$SUBMISSION_ID" "$BODY" >/dev/null; then
  if [ -n "$ADOPTED" ] && ui_draft_refused; then
    replace_ui_draft
  else
    exit 1
  fi
fi

if [ "${DRY_RUN:-0}" = "1" ]; then
  # The proof: what did the API store? Read the submission back and compare
  # with what was sent. A "Base" here, or a different tier or override set,
  # means a real publish would not have preserved the prices.
  STORED=$(request GET "$API/$STORE_APP_ID/submissions/$SUBMISSION_ID")
  SENT_PRICING=$(jq -cS '.pricing | {priceId, marketSpecificPricings}' <<<"$BODY")
  GOT_PRICING=$(jq -cS '.pricing | {priceId, marketSpecificPricings}' <<<"$STORED")
  echo "Sent:   $SENT_PRICING"
  echo "Stored: $GOT_PRICING"
  if [ -n "$NOTES_SENT" ]; then
    STALE=$(stale_notes "$STORED")
    echo "What's new: ${STALE:+not stored for $STALE}${STALE:-stored as sent}."
  fi
  # Delete before judging, so a failed dry run never leaves a submission
  # behind to block the next real one.
  request DELETE "$API/$STORE_APP_ID/submissions/$SUBMISSION_ID" >/dev/null
  trap 'rm -rf "$WORK"' EXIT
  if [ "$SENT_PRICING" = "$GOT_PRICING" ] && [ "$(jq -r .priceId <<<"$GOT_PRICING")" != "Base" ]; then
    finish dry-run "DRY RUN OK: the API stored the pricing exactly as sent. Dry-run submission deleted."
  fi
  echo "DRY RUN FAILED: the API did not store the pricing as sent. Dry-run submission deleted." >&2
  exit 1
fi

echo "Uploading the package..."
UPLOAD_URL=$(jq -r '.fileUploadUrl' <<<"$SUBMISSION")
( cd "$(dirname "$MSIX_PATH")" && zip -q -j "$WORK/package.zip" "$MSIX_NAME" )
UPLOAD_CODE=$(curl -sS -X PUT -H "x-ms-blob-type: BlockBlob" \
  --data-binary "@$WORK/package.zip" -o /dev/null -w '%{http_code}' "$UPLOAD_URL")
[[ "$UPLOAD_CODE" =~ ^2 ]] || { echo "Package upload -> HTTP $UPLOAD_CODE" >&2; exit 1; }

echo "Committing..."
COMMIT=$(request POST "$API/$STORE_APP_ID/submissions/$SUBMISSION_ID/commit")
STATUS=$(jq -r '.status // "unknown"' <<<"$COMMIT")
echo "Submission $SUBMISSION_ID is now $STATUS."

# Committed: the submission belongs to Partner Center now, not to the trap.
trap 'rm -rf "$WORK"' EXIT

case "$STATUS" in
  CommitStarted|PendingPublication|Publishing|Published) ;;
  *) echo "Unexpected status after commit: $STATUS" >&2; exit 1 ;;
esac

# The commit is processed after the call returns, and that is where the
# package and listings are validated. 2.8.0 reported CommitStarted here and
# went CommitFailed minutes later (its package declared fr-FR, which had no
# listing), with nothing in the log to say so. Wait for the outcome.
WAITED=0
while [ "$STATUS" = CommitStarted ] && [ "$WAITED" -lt "${STORE_COMMIT_WAIT:-900}" ]; do
  sleep "${STORE_POLL_SECONDS:-15}"
  WAITED=$((WAITED + ${STORE_POLL_SECONDS:-15}))
  SUBMISSION_STATUS=$(request GET "$API/$STORE_APP_ID/submissions/$SUBMISSION_ID/status") || break
  STATUS=$(jq -r '.status // "unknown"' <<<"$SUBMISSION_STATUS")
done
echo "Submission $SUBMISSION_ID is $STATUS."
if [ "$STATUS" = CommitFailed ]; then
  echo "Partner Center could not process submission $SUBMISSION_ID:" >&2
  status_errors <<<"$SUBMISSION_STATUS" >&2
  echo "Fix it in Partner Center and submit it there: $SUBMISSIONS_URL/$SUBMISSION_ID" >&2
  exit 1
fi

# The listings as the API stored them. For 2.8.0 the PUT carried the notes
# and Partner Center still showed 2.7's; whether that was the failed commit
# or the API ignoring the field, a mismatch here says which.
if [ -n "$NOTES_SENT" ]; then
  STORED=$(request GET "$API/$STORE_APP_ID/submissions/$SUBMISSION_ID") || STORED='{}'
  STALE=$(stale_notes "$STORED")
  if [ -n "$STALE" ]; then
    MESSAGE="The Store did not keep What's new for: $STALE. Paste it from $RELEASE_NOTES_FILE in Partner Center."
    echo "::warning title=Microsoft Store::$MESSAGE"
    [ -z "${GITHUB_STEP_SUMMARY:-}" ] || printf '%s\n\n' "$MESSAGE" >> "$GITHUB_STEP_SUMMARY"
  else
    echo "What's new is stored in every listing."
  fi
fi

if [ -n "$REPLACED" ]; then
  finish replaced "Draft submission $REPLACED was made in Partner Center and the API cannot update it, so it was deleted (anything edited on it did not carry over; the workflow keeps it as the store-draft artifact). Submission $SUBMISSION_ID with $VERSION is now $STATUS. $SUBMISSIONS_URL/$SUBMISSION_ID" warn
fi
if [ -n "$ADOPTED" ]; then
  finish adopted "Adopted draft submission $SUBMISSION_ID with $VERSION; it is now $STATUS. $SUBMISSIONS_URL/$SUBMISSION_ID"
fi
finish published "Submission $SUBMISSION_ID with $VERSION is now $STATUS. $SUBMISSIONS_URL/$SUBMISSION_ID"
