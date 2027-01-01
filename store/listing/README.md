# Microsoft Store listing text

Ready-to-paste listing text for Partner Center, one file per listing
language. The listing itself lives only in Partner Center:
`scripts/publish_store.sh` clones the last submission and swaps the package,
so nothing here is submitted automatically and a release never changes the
listing.

Each file has the same sections, in the order Partner Center's *Store
listings* page asks for them: short description, description, product
features (at most 20 bullets of at most 200 characters each), and search
terms. `test/store_listing_text_test.dart` checks those limits.

To publish: open a new submission, paste the sections into the matching
fields of each language, and submit. That submission goes through
certification like any other, so do it when no release submission is in
flight (see *Store pricing and `publish-store.yml`* in `docs/agents/releases.md`).
`dart run scripts/check_store_listing.dart --market DE --locale de-DE` reads
back what customers see afterwards.

## What changed against the live listing (2026-12-06)

- **French listing.** `fr-FR.md` is new: the en-US listing in French, with
  the app's own French names for its screens and options. fr-FR is marked
  Removed in Partner Center since 2.8.0; add it back there with this text
  and the existing screenshots.

## What changed against the live listing (2026-12-04)

- **French.** The app ships eleven UI languages, French included, so the
  feature bullet says so. The MSIX now declares fr-FR as well, which made
  Partner Center add an empty fr-FR listing and fail 2.8.0's commit; the
  listing was marked Removed in submission 86 (like ko-KR), so France keeps
  the English listing until a French one is written.

## What changed against the live listing (2026-12-02)

- **Device limit.** A Pro licence key works on up to three devices per seat,
  and German law wants that said before purchase, so the PRO section says
  so. Not submitted yet: paste it with the next listing edit.

## What changed against the live listing (2026-11-29)

- **WSL containers.** The Containers page (More tools → Still being tested)
  drives WSL's own `wslc` engine next to Docker and Podman. New section and
  feature bullet; the intro names it.
- **Docker images.** Both ways in are named the way the app names them:
  *Docker image* (pulled from a registry, no Docker needed) and *On this
  PC* (an image already in the user's Docker).
- **Windows on Arm.** On an Arm PC the catalogue and Docker imports fetch
  Arm64 images. The Store package is x64 only today (the Store page says
  "x64"); it runs on Arm through emulation, so the text promises Arm64
  *distros* from the Store build and points to GitHub for the native Arm64
  app. Once `publish-store.yml` also uploads the `-arm64` MSIX, drop the
  "on GitHub" half.
- Templates became portable `.wsl` packages, the AI Workspace gained
  OpenCode in en-US, and the app ships ten UI languages, not nine.
