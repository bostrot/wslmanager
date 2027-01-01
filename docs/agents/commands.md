# Commands

Moved word for word from `AGENTS.md`, which links here.

## Commands

| Task | Command | Notes |
|------|---------|-------|
| Get deps | `flutter pub get` | 2-3 min, do not cancel |
| Static analysis | `flutter analyze --no-fatal-infos` | Must pass before PR; the same gate `macos.yml` runs. Warnings and errors fail it, the pre-existing style infos do not |
| Run tests | `flutter test` | Needs WSL installed; 2-5 min |
| Run e2e tests | `flutter test integration_test/` | UI click-through tests; ~4 min |
| Run dev | `flutter run -d windows` | Hot reload enabled |
| Build release | `flutter build windows` | 3-8 min; output in `build/windows/x64/runner/Release/` |
| MSIX package | `dart run msix:create` | Config in `pubspec.yaml` under `msix_config` |
| Check translations | `dart run scripts/check_translations.dart` | Run before every build; CI gate |
| Check README translations | `dart run scripts/check_readme_translations.dart` | Structural sync of `readme/README_*.md` against `README.md`; also asserted by `test/check_readme_translations_test.dart` |
| Build macOS app | `scripts/build_macos.sh` | Builds + signs `vmctl`, then `flutter build macos`; needs full Xcode |
| Run dev (macOS) | `VMCTL_ONLY=1 scripts/build_macos.sh` then `flutter run -d macos` | The helper step is **not optional** and `flutter run` never does it — see below |
| vmctl Swift tests | `scripts/test_vmctl.sh` | Works with Command Line Tools only |
| Runner XCTests (macOS) | `flutter build macos --debug && xcodebuild test -workspace macos/Runner.xcworkspace -scheme Runner -configuration Debug -destination 'platform=macOS'` | `AppDelegate` deep-link tests in `macos/RunnerTests/`; needs full Xcode |

**Required setup:** `flutter config --enable-windows-desktop` (Windows) / `flutter config --enable-macos-desktop` (macOS)

**macOS dev runs need a signed `vmctl` first.** VMs are created by the Swift
helper, not by the Flutter app, and Virtualization.framework only answers a
process holding `com.apple.security.virtualization`. `swift build` signs its
output ad-hoc with `get-task-allow` alone, so the helper has to be re-signed
with `macos/vmctl/vmctl.entitlements` — which is what `VMCTL_ONLY=1
scripts/build_macos.sh` does, installing the result to `~/Library/Application
Support/WSLManager/bin/vmctl`. That path sits ahead of the repo's `.build/`
output in the `findVmctlHelper` candidate chain
(`lib/api/apple/apple_vm_api.dart`), so an install is what keeps a debug run off
the unsigned binary. Miss it and the app starts normally but every VM start
fails with `VZErrorDomain Code=2 "The process doesn't have the
"com.apple.security.virtualization" entitlement."`. **Re-run it after any change
under `macos/vmctl/`** — `flutter run` rebuilds Dart only, so an edited helper is
silently the old one. `helperPath()` re-resolves per call, so a running
`flutter run` session picks up a freshly installed helper without a restart.
