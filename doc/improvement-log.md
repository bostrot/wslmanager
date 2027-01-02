# Daily improvement log

One line per run of the daily improvement job: date · area · change · PR.

## Log

- 2026-11-20 · User experience · Filter the Home instance list by name once it holds six or more instances · https://github.com/bostrot/wslmanager/pull/323
- 2026-11-23 · Localization · Say "Work stopped." and "Saving Work as a template..." as whole translated sentences under the instance's own label · https://github.com/bostrot/wslmanager/pull/326
- 2026-11-24 · Bug fix · Point the TurnKey Linux source at TurnKey's own mirror (the RWTH copy 404s) and read single-quoted and absolute links · https://github.com/bostrot/wslmanager/pull/327
- 2026-11-25 · User experience · Ctrl+F (Cmd+F on macOS) jumps to the Home instance filter, F5 reloads the list · https://github.com/bostrot/wslmanager/pull/328
- 2026-11-25 · User experience · Default keyboard shortcuts: Ctrl+N, Ctrl+,, Ctrl+1…9, Ctrl+Tab, F1, a Ctrl+/ cheat sheet, and arrow-key selection with Enter, F2, Delete, Ctrl+D, Ctrl+Shift+T/S on Home · https://github.com/bostrot/wslmanager/pull/329
- 2026-11-26 · Reliability · AI Workspace keeps a tool's last confirmed status unless WSL or vmctl explicitly says the workspace is gone, instead of reading any "not found" as "not installed" · https://github.com/bostrot/wslmanager/pull/330
- 2026-11-27 · Reliability · Say why the TurnKey Linux list could not load (HTTP status, unreachable, or no images) as a translated error, and time out a hung mirror after 20 s · https://github.com/bostrot/wslmanager/pull/331
- 2026-11-29 · User experience · Add a free-text note to each instance, shown under its name, kept in backups (groups/tags can join the same per-instance object later) · https://github.com/bostrot/wslmanager/pull/332
- 2026-11-29 · Documentation · README (all nine languages) and ready-to-paste en-US/de-DE Store listing text advertise WSL containers (`wslc`), Docker-image import and the Arm64 builds · https://github.com/bostrot/wslmanager/pull/333
- 2026-11-29 · Localization · Name the system CJK fonts (Microsoft YaHei UI first for zh_CN, JhengHei, Yu Gothic, Malgun Gothic) as the text fallback, ordered by app then system language, so Chinese stops rendering as tofu (#322); translate the leftover English strings in zh_CN/zh_TW/ja/ko · https://github.com/bostrot/wslmanager/pull/337
- 2026-11-29 · User experience · Show each running WSL instance's IP on its Home row (click to copy), looked up when it starts; mirrored networking says "mirrored" next to the shared host address · https://github.com/bostrot/wslmanager/pull/335
- 2026-11-29 · Feature · System tray icon (show/hide, start/stop/open instances, quit) with minimize/close to tray, "Start WSL Manager with Windows" (Run key, or the MSIX startup task for the Store build), and per-instance "Keep running" held by a `wsl --exec sleep` session · https://github.com/bostrot/wslmanager/pull/336
- 2026-11-29 · User experience · Copy, move and save-as-template show a live progress bar (bytes, percent, speed, ETA where the total is exact, elapsed time otherwise), copy and template exports can be cancelled, and success, failure and cancel each get their own message · https://github.com/bostrot/wslmanager/pull/334
- 2026-11-30 · Localization · Download progress, sync and download-failure notices are whole translated sentences with the name and numbers in placeholders (Japanese/Korean/Turkish word order, Turkish `%42`, "Layer" no longer English) · https://github.com/bostrot/wslmanager/pull/343
- 2026-12-01 · Feature · Mark the default WSL instance (the one a plain `wsl` opens) on its Home row and add a "Make default" button to every other row · https://github.com/bostrot/wslmanager/pull/344
- 2026-12-02 · Feature · Containers rows show the health check verdict (healthy / unhealthy / starting), a state dot, the engine's own status text, and "Restarting"/"Paused" instead of folding those into running/stopped · https://github.com/bostrot/wslmanager/pull/348
- 2026-12-08 · Bug fix · A paused container's row offers Resume (`docker/podman unpause`) instead of a Start the engine refuses, and Delete forces the removal of a paused container like a running one · https://github.com/bostrot/wslmanager/pull/356
- 2026-12-09 · User experience · Start, Stop, Make default, Rename and Delete on a Home row show their result at once (the list re-reads right away and again 1.5 s later) instead of after the next 5 s poll · https://github.com/bostrot/wslmanager/pull/357
- 2026-12-10 · Localization · Sizes, transfer speeds and download progress use the app language's decimal separator (`1,50 GB` in German, French, Spanish, Portuguese, Hungarian, Turkish) instead of always a point · https://github.com/bostrot/wslmanager/pull/358
- 2026-12-14 · Bug fix · `container_start` (MCP clients and the AI chat) resumes a paused container with `unpause` instead of passing on the engine's "cannot start a paused container" refusal · https://github.com/bostrot/wslmanager/pull/363
- 2026-12-15 · Reliability · Copy no longer fails with "File not found" when an instance's recorded folder has no `ext4.vhdx` (moved with `wsl --manage --move`, stale path); it falls back to export and import, and a finished copy is no longer called a failure because its output contains "Error" · https://github.com/bostrot/wslmanager/pull/364
- 2026-12-16 · Localization · Percentages in download, copy, update and VM progress follow the app language (`42 %` in German, French and Spanish, `%42` in Turkish) and a download no longer reads 100% before it has finished · https://github.com/bostrot/wslmanager/pull/368
- 2026-12-21 · User experience · Start, Stop, Keep running and Open terminal from the tray, instance-changing MCP/AI chat tool calls and the web dashboard's card actions update the Home list at once instead of after its next 5 s poll · https://github.com/bostrot/wslmanager/pull/372
- 2026-12-22 · Bug fix · A Docker image that runs as a uid (`USER 1001`, Bitnami and distroless images) opens as that uid's account from the new instance's `/etc/passwd`, instead of as root behind a "pick a user name yourself" notice; if the uid has no account, the create says so · https://github.com/bostrot/wslmanager/pull/383
- 2026-12-23 · Accessibility · Status bar messages (started, stopped, failed, downloaded) and the Add instance failure banner are announced to Narrator, NVDA and VoiceOver, with progress paced to one reading every 20 s · https://github.com/bostrot/wslmanager/pull/386
- 2026-12-28 · Feature · A running container's row has an "Open port 8080" button per published port that opens it in the browser · https://github.com/bostrot/wslmanager/pull/393
- 2026-12-29 · User experience · Container and pod logs open at once at the newest line, with Refresh and Copy buttons, inline errors and no terminal colour codes · https://github.com/bostrot/wslmanager/pull/401
- 2026-12-30 · Accessibility · Errors shown inside dialogs (backup, file transfer, shared folders, VM resize, resources and sign-in, new container, share snippet, updates, name prompts) are read out by screen readers when they appear · https://github.com/bostrot/wslmanager/pull/405
- 2026-12-31 · Bug fix · A comment behind a value or a section in `.wslconfig` and `wsl.conf` (`memory=4GB # for the build`) is no longer read as part of the value, which showed wrong settings and blocked saving; it stays in place when the value changes · https://github.com/bostrot/wslmanager/pull/406

## Lessons from reviews

- None yet: #323–#386 merged without review comments on the code (the two
  comments on #356/#357 were CI and merge-order notes), and no
  `daily-improvement` PR has been closed unmerged (checked 2026-12-28).
- Still none on 2026-12-31: everything up to #393 is merged, #401 and #405
  are open without comments.

## Ideas backlog

- **Duplicate keys show the wrong one.** WSL uses the first of two lines with
  the same key, and `IniConfigFile.get`/`set` do too, but `toMap()` (what the
  settings pages read) returns the last. With `memory=4GB` and further down
  `memory=8GB` the page shows 8 GB while WSL uses 4. `toMap` should keep the
  first.
- **`;` in `wsl.conf`.** The app treats a `;` line as a comment there; WSL's
  parser (`src/shared/configfile/configfile.cpp`) knows only `#` and warns
  about the line. Harmless today, but the doc comments claim otherwise.

- **Docker image defaults are skipped for a cached image.** When the
  image's rootfs is already downloaded, `createInstance` skips
  `DockerImage.getRootfs`, and with it the `config.json` read that sets the
  start user, start command and (now) the uid. A second instance from the
  same image therefore opens as root with no start command. Reading the
  cached `config.json` (or keeping it next to the tarball) would fix both.
- **Schema-1 manifests take the oldest `USER`.** The V1 history loop in
  `docker_images.dart` matches any `Cmd` element containing `USER` and lets
  the last one written win, which is the oldest layer. Schema 1 is almost
  gone from registries, so this is low priority.
- **Close issue #321.** The setting it asks for ("don't recreate the
  ai-workspace distro after I delete it") shipped in `2c2e2d0`
  (`AiWorkspaceService.autoProvisionPrefKey`), but the issue is still open.
  Needs a maintainer reply pointing at the release that carries it.
- **Stale translation keys.** `de.json`, `pt.json`, `zh_CN.json`, `zh_TW.json`
  each carry one or two keys `en.json` no longer has. Harmless, but
  `check_translations.dart` could flag extras as well as gaps.
- **WSL Containers (`wslc`) went GA on 2026-09-29**
  (https://blogs.windows.com/windowsdeveloper/2026/09/29/wsl-containers-now-generally-available/)
  and added `wslc container restart` and `wslc container cp`. The Containers
  screen already drives `wslc`; check whether restart and copy-in/out are
  exposed for it.
- **Remaining glued strings.** `'${'downloading-text'.i18n()}...'` in
  `create_dialog.dart` is fine, but `settings_screen.dart`
  (`'wslupdated-text' + result`), `provisioning_screen.dart`
  (`'playbookstopped-text' + counts`) and `changelog_dialog.dart`
  (`'changelog-text' + version`) still append values to a sentence. A
  source-level guard (`'${'…-text'.i18n()} $value'` in `lib/`) could keep new
  ones out.
- **Locale-aware numbers, the rest.** Sizes, speeds (2026-12-10) and
  percentages (2026-12-16) follow the app language, but the Hetzner monthly
  price on Cloud rows is `toStringAsFixed(2)` (shared with MCP output, so it
  needs a display-only formatter), and the AI chat's `step N · 1.2k tokens`
  line is English-only. The sale badge's `50%` (`lib/api/pricing.dart`) is
  still glued too; it is pricing code, so it is left to the maintainer.
- **Tidy TurnKey names.** Scraped names keep the version and a trailing
  space (`Debian 12 Turnkey Core 18.0 `), and the mirror lists Debian 11 and
  12 builds of each appliance side by side. Renaming changes the cache file
  a download is stored under (`rootfsDisplayName`), so it needs a migration.
- **`defaultRepoLink` in `constants.dart` is now unused** (the live default
  is `turnkeyRepoLink` in `lib/api/rootfs_repo.dart`). Remove it the next time
  `constants.dart` is changed by hand on purpose.
- **Ctrl+E / Ctrl+I.** Not bound: no instance has an export action of its
  own (Save as template is the closest), and importing lives inside Add
  instance, which Ctrl+N already opens. Bind them if either gets a button.
- **Announce the last inline errors.** Dialog errors go through
  `announceError` since 2026-12-30. Still silent for a screen reader: the
  mount dialog's "path required" (left alone because #400 changes that file),
  Classic's AI Workspace and settings banners, and the per-instance failure
  lines under a finished backup in Classic.
- **Share snippet hides its error.** A failed sign-in or pull request shows
  only a closed "Technical details" link (`share_snippet_dialog.dart`), even
  for the translated "sign-in timed out" sentence. It needs a visible sentence.
- **Restart policy for new containers.** WSL 3.1 (2026-12-11) adds
  `on-failure` and `unless-stopped` to `wslc`
  (https://linuxiac.com/microsoft-releases-wsl-3-1-with-official-azure-linux-4-support/),
  which Docker and Podman already have, so the create form could offer one
  choice for all three, gated on the WSL version for `wslc`.
- **Listen to the announcements on Windows.** Nobody has run the app with
  Narrator or NVDA since the row buttons were named (#310) and status
  messages were announced. Worth ten minutes by ear, including whether two
  messages in quick succession are both read.
- **`license_screen_widget_test.dart` depends on test order.** Two tests need
  an earlier one in the file to have set `Notify.message`, so
  `flutter test --total-shards` fails on them. A stub in `setUpAll` fixes it.
- **WSL 3.1 preview.** Press coverage (https://phoronix.com/news/Windows-WSL-3.1-Released)
  reports automatic container restart and network management in `wslc`. Once
  it is stable, check whether the create-container dialog's options should
  offer a restart policy for `wslc` as well.
- **Settings check for the TurnKey address.** The same three answers
  (`rootfsListingProblem`) could validate "Extra repo for Distros" as it is
  saved, instead of only when the TurnKey Linux source is next opened.
- **Mirror URLs in notices are not links.** The new TurnKey errors name the
  address; a "Copy address" or "Open in browser" action on the InfoBar would
  save retyping it.
- **Other English-substring matches on WSL output.** Grep for
  `.contains('not found')`/`toLowerCase().contains(` on `stderr` across
  `lib/api/` — AGENTS.md says to match `Wsl/…` codes via `wslErrorCode()`.
  Checked 2026-12-01: `wsl --list --quiet` and `--list --running --quiet`
  exit 0 with empty output when there is nothing to list (WSL's
  `WslClient.cpp` skips the error under `--quiet`), so the English/German
  "no installed distributions" match in `WSLApi.list()` only matters for
  very old inbox WSL. Not worth a change on its own.
- **Default WSL version.** `setVersion` and `wsl --set-default-version` are
  still MCP/terminal-only. A per-row "Convert to WSL 1/2" needs a
  confirmation and a progress state (it rewrites the disk), so it is a run
  of its own.
- **`wslc` pause/unpause.** Check on a WSL 2.9.3+ host whether `wslc` has
  `pause`/`unpause` (Microsoft's docs list neither) and lift the refusal in
  `ContainerService.unpause` — and the `wslc` skip in `startOrResume` — if
  it does.
- **Local Flutter ahead of CI.** On Flutter 3.50.1 `flutter analyze` fails
  on `test/layer_processor_test.dart` (`package:test` is not a direct dev
  dependency) and `test/badge_pill_test.dart` fails to compile (constant
  evaluation); CI's pinned 3.41.6 is green. Adding `test` to
  `dev_dependencies` or importing `flutter_test` would fix the first.
- **Container health in the MCP tools and tray.** `ContainerInfo.health`
  could go into `summary` / `container_list` output and the AI chat, and an
  unhealthy count could go on the Containers pane item as an `infoBadge`.
- **Copy could look up the real disk.** `copyVhd` now falls back to export
  and import when the recorded folder has no `ext4.vhdx`; reading the
  distro's `BasePath` from `WslRegistry` first would keep the fast VHD copy
  for moved distros too (needs a Windows host to verify the registry path).
- **Backlog entry for WSL version is stale.** `wsl_version_dialog.dart`
  already converts per distro and sets the default (Settings); drop the
  "Default WSL version" idea above when next editing the backlog.
- **Sparse disks for existing instances.** `wsl --manage <distro>
  --set-sparse true` lets an existing VHDX give freed space back; the app only
  has the global `sparseVhd` key, which affects new instances. WSL disabled
  sparse disks for a while over data corruption (microsoft/WSL#13075, needed
  `--allow-unsafe`), and 3.0.2 reportedly turned the refusal into a warning.
  A per-row action needs that warning in a confirmation, a stopped instance
  and a WSL-version gate, so it is a run of its own.
- **Not worth doing: "don't poll while hidden in the tray".** Checked
  2026-12-28: it already pauses. Flutter turns frames off once the window is
  hidden or minimised (`AppLifecycleState.hidden`), and Home only lists
  instances from `build`, so a widget test counted no `list()` call in 30 s
  hidden and one right after coming back. Two leftovers to check on Windows:
  whether a start straight into the tray also counts as hidden, and that a
  service chosen at create time installs only once the window is shown,
  because `_installPendingRecipes` runs from the same `build`.
- **More `InstanceChanges` sources.** The container screen's actions and the
  Cloud screen's pull-back (a new local instance) don't notify yet; the
  pull-back should, since it creates an instance Home only finds at its
  next poll.
- **Follow a log live.** The log dialog reads the last 200 lines and rereads
  them on Refresh. `docker logs --follow` / `kubectl logs -f` would stream,
  but needs `startPersistent`, a line cap and a child that is killed when the
  dialog closes (also over SSH). A "last 200 lines" hint would help as well.
- **Log lines are grouped by stream, not by time.** `ContainerService.logs`
  puts all of stderr after all of stdout, so a program that writes to both
  ends on its errors rather than on its latest line. Reading with
  `--timestamps`, merging by them and stripping them again would fix the
  order.
- **`wslc start` with several containers.** Reported for the WSL 3.1.0
  pre-release (https://www.it-connect.tech/wsl-3-1-azure-linux-4-container-restarts-security-improvements-and-more/);
  a "Start all stopped" action could use it once it is stable.
