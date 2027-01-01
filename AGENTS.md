# WSL2 Distro Manager — Agent Instructions

## What This Is
Flutter desktop app for managing WSL distributions on Windows x64 (primary target), with a native macOS port that manages Linux/macOS VMs through Apple's Virtualization.framework instead. Uses Provider for state management and `fluent_ui` for Windows-native UI.

## Key Directories
- `lib/api/` — WSL, Docker, archive core logic (`lib/api/containers/` = the Docker/Podman front end, `lib/api/cloud/` = the cloud-provider front end)
- `lib/screens/` — main app screens
- `lib/i18n/` — localization JSON files (no country codes, e.g. `en.json`, not `en_US.json`)
- `installer/` — Inno Setup config (`setup.iss`) and payload scripts
- `windows/` — Flutter Windows platform project (CMake, runner)
- `scripts/` — build helpers and translation checker
- `lib/design/` — the New design, what people get (`lib/screens/` is Classic); `lib/nav/` — router and window frame
- `macos/` — macOS runner and the Swift helper `vmctl`; `test/`, `integration_test/` — tests
- `docs/agents/` — the detailed rules, by topic (see the table below)

## Full Local Check
Run what CI runs (`test.yml`, `macos.yml`) before pushing:

```
dart run scripts/check_translations.dart
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter test --dart-define=GITHUB_CLIENT_ID= test/github_publish_test.dart
```

On macOS also `scripts/test_vmctl.sh`, `scripts/test_homebrew_cask.sh`, `scripts/test_store_pricing.sh`, `scripts/test_publish_store.sh`; on Windows `flutter build windows --release`. All commands and the macOS `vmctl` signing step: `docs/agents/commands.md`.

## Post-Change Verification
After implementing or changing anything in the code, run the following to check for errors:
1. `flutter analyze` — catch static analysis issues
2. `flutter test integration_test/` — verify UI flows still work end-to-end
3. `flutter run -d windows` — verify the app builds and runs without runtime errors on Windows

## Rules That Are Never Broken
Each line is explained in the file named in the table below. Read it before working there.

**Security and privacy**
- Never ship a client secret or any other secret in the app.
- The MCP server binds `127.0.0.1` only, with a bearer token; it offers no create, remove, export or move. The tunnel is opt-in.
- The web dashboard and distro sync listen on the LAN on purpose; every dashboard request needs its token.
- What a chat runs in a WSL sandbox goes through `SandboxWall`; never as root, never another way.
- Validate container names and remote targets before they reach argv.
- Never live-test the `cloudflared` download or tunnel; inject the test seams.

**WSL and processes (silent data or behaviour bugs)**
- Build in-distro `wsl` arguments only with `wslExecArgs`/`wslShellArgs` (`--exec`), `runInShell: false`; never `splitShellArgs()` into them.
- Remote commands go through `remoteHostCommand()`; never hand-quote for `ssh`.
- No `pkill -f` in a `bash -c` script; use `_killByPattern()`.
- Never match localized `wsl.exe` error text; match `WSL_E_*` codes.
- Values for PowerShell go through `powerShellStringExpression`, windows are opened through `cmdCommand`; no `runInShell: true`.
- A backend keeps the `WslHost` it was built with; only `WslHost.choose()` writes the setting.
- In-distro config writes go through `WSLApi._serialiseConfigWrite`.
- Store installs: map `--import` sources and `--export` targets with `PackageRedirect`, never an install location.

**Data and money**
- A cloud pull-back imports under a new name, never over the source instance.
- A later move never replaces or clears an earlier `MoveNote`.
- Never edit Store prices in the Partner Center UI; they are set in `store/pricing.json`.
- Never run `publish_store.sh` against the real API as a test.
- A released dmg or Arm64 asset is immutable: never re-upload with `--clobber`.
- Pro is a one-time purchase, not a subscription; do not add one.
- Never wrap `LicenseManager()` in `ChangeNotifierProvider(create:)`; use `.value`.

**Releases and repository**
- Never commit a changed `lib/components/constants.dart`.
- Never push the community catalogue to `main`; never build it on the client.
- Released updaters rely on `/RESTARTAPPLICATIONS` and the `wsl-manager-update` folder; keep both.
- All user-facing strings go through i18n; editing `README.md` means editing all translations.
- Never put logic into a page of one design.

## Read This Before You Work On ...

| Topic | File | Needed when |
|-------|------|-------------|
| Commands, macOS dev run | `docs/agents/commands.md` | Building or running anything, or changing `macos/vmctl/` |
| Tests | `docs/agents/testing.md` | Writing or debugging any unit, widget or integration test |
| UI, i18n, designs, navigation | `docs/agents/ui.md` | Touching a widget, page, route, `fluent_ui` control, string or README |
| WSL and subprocesses | `docs/agents/wsl-subprocess.md` | Running `wsl`, `ssh`, PowerShell or any process; paths, mounts, timeouts, disk space |
| State, licensing, updates | `docs/agents/state-licensing.md` | Pro gating, prices, sales, self-update, AI chat, `Notify` messages, providers |
| Backends | `docs/agents/backends.md` | Config writes, remote WSL, per-PC settings, macOS/Apple VMs, `VmBackend` |
| AI Workspace | `docs/agents/ai-workspace.md` | Hermes, OpenClaw, Open WebUI, OpenCode: install, status, dashboard |
| MCP, tunnel, web dashboard, sandbox chat, GitHub sharing | `docs/agents/mcp-web.md` | The sandbox, or anything that listens on a port, exposes tools or signs in to GitHub |
| Containers, cloud, tray | `docs/agents/features.md` | Docker/Podman screen, cloud deploys and provider tokens, autostart, keep running |
| Catalogues and rootfs | `docs/agents/catalogues.md` | `images.json`, `cdn/scripts.json`, CPU architecture, image downloads, opening windows via `cmd /c` |
| Build order, versions, releases | `docs/agents/releases.md` | Version bumps, workflows, Arm64, installer, Store, Homebrew |

New details go into the matching file in `docs/agents/` (or a new one listed in this table), not here. `AGENTS.md` stays under 12 KB; `test/agents_md_test.dart` fails above 15 KB or when the table names a missing file. Do not `@`-include these files.

## Commits
Applies to every agent and tool that commits here — Maestro, Claude Code,
Copilot, opencode, anything else.

- **One author, always: `Eric Trenkel <eric@bostrot.com>`.** Do not add a second
  author, and do not add `Co-Authored-By:` trailers.
- **No tool attribution.** No `Generated with …`, no `Claude-Session:`, no
  session links, no bot signatures, no emoji footers — not in commit messages
  and not in PR descriptions. A reader should not be able to tell which tool
  wrote the change.
- **Plain sentences, no prefixes.** Commit subjects and PR titles are plain
  sentences that start with an uppercase letter and say what changed, e.g.
  `Filter the home instance list by name`. No Conventional Commits prefixes
  (`feat(ui):`, `fix:`, `docs:`, …). Older history uses them; leave it be.
- **Short and descriptive.** One line, imperative, no trailing period. Say what
  changed and why it matters, not which files moved.
- Add a body only when the *why* is not obvious from the subject. Wrap at ~72
  characters. No checklists, no summaries of the diff.
- Release notes are GitHub's generated notes (`gh release create
  --generate-notes` in `releaser.yml`), built from merged PR titles, so the PR
  title is what ends up in the changelog.

Examples to match:

```
Filter the home instance list by name
Ask Store installs to rate through the native rating sheet
Pin the Flutter SDK and upgrade re_editor to fix broken builds
Trim over-explanatory comments
```
