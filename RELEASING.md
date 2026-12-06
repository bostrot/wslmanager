# Releasing

A release is a version bump on `main` (`version:` in `pubspec.yaml`). The
Releaser builds it, creates the GitHub release and dispatches the Store,
WinGet and Scoop publishes; see the Release Pipeline section of `AGENTS.md`
for how each part works. This page is the part that needs a person.

## Microsoft Store

`publish-store.yml` runs on every release and again daily at 03:41 UTC, and
publishes the latest release whenever the Store is behind it. Its job summary
says what happened:

| Result | Meaning | What to do |
|--------|---------|------------|
| `published` | New submission created and committed | Nothing |
| `adopted` | A pending API-made draft was given the new package and committed | Nothing |
| `replaced` | A pending draft made in the Partner Center UI was deleted and a fresh submission published | Redo any listing edits that were on it; its JSON is the run's `store-draft` artifact |
| `deferred` | An older submission is still in certification | Nothing; the daily run publishes once it clears |
| `already-submitted` / `up-to-date` | The Store already has this version | Nothing |
| failure | A failed submission is pending, or the API refused something else | Look at it in Partner Center, then re-run |

**Drafts made in the Partner Center UI.** The submission API can read such a
draft but not write to it: the PUT answers `409 InvalidState`, "Cannot update
the submission because it is in the state 'None'". That stopped the 2.7.0
publish (the MSIX was uploaded by hand). The script now deletes that draft
and starts over from a clone of the live submission, but only after
re-reading it and finding the same uncommitted `PendingCommit` draft. A
submission that is committed, in certification or published is never
deleted. To keep listing edits out of this, make them after the release's
submission has gone through, or commit the draft yourself before a release.

**What's new.** Every release states its Store release notes in
`store/release-notes.json`: the version they belong to and one text per
listing language (a language without its own text gets `en-us`). The
publish writes them into each listing, and only for that version, so update
the file in the version bump PR.
After committing, the publish waits for Partner Center to process the
submission, fails with the API's own errors if that fails, and warns when a
listing did not keep the notes it was sent. For 2.8.0 Partner Center still
showed the 2.7 notes after the commit failed; if the warning appears on a
good commit, paste the notes in Partner Center before certification ends.

**Package languages need a listing.** Every language in
`msix_config.languages` needs a Store listing, or must be marked Removed
under Store listings (ko-KR and, since 2.8.0, fr-FR are). Otherwise Partner
Center adds an empty listing and the commit fails (`CommitFailed`), which is
what happened to 2.8.0's first submission.

Prices are stated in `store/pricing.json`; never edit them in the Partner
Center UI (see `AGENTS.md`).

## WinGet

`publish-winget.yml` opens the manifest PR on `microsoft/winget-pkgs` with
the `WINGET_TOKEN` secret. That token is a classic PAT of the owner's and
needs the **`workflow`** scope besides `public_repo`: the action syncs the
fork of `winget-pkgs` before branching, and GitHub refuses a push that
updates the fork's workflow files without it. When it expires, the owner
renews it with both scopes and replaces the secret.
