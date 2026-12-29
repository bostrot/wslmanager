#!/usr/bin/env bash
# Runs installer/setup.iss for real, under Wine in Docker, and counts how often
# it starts the app: once after an update the app asked for, never after a
# silent install by WinGet or by hand, by a setup that had administrator rights
# from the start, or from another folder. Needs Docker and Go; about a minute.
#
# Wine has no administrator prompt. So the other half of a setup that asked, the
# process which starts the app for it, is Inno Setup's own debugging one, and its
# window goes to the setup in the real parameter, /SPAWNWND=. That the app comes
# back without administrator rights is only visible on Windows. The VC++ runtime
# check is stubbed and the setup is built for 32-bit Wine.
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE=amake/innosetup@sha256:26a5d82c288fb243aacb5919e528fe3a35a11ec510cbcd79131b32d2c28a2d19
LAB=$(mktemp -d)
NET=wslm-setup-$$
trap 'docker rm -f "$NET" >/dev/null 2>&1; docker network rm "$NET" >/dev/null 2>&1; rm -rf "$LAB"' EXIT

mkdir -p "$LAB/app" "$LAB/src/installer/payload"
cat > "$LAB/app/main.go" <<'GO'
package main

import "os"

func main() {
	f, _ := os.OpenFile(`C:\launched.txt`, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0644)
	f.WriteString("started\n")
	f.Close()
}
GO
mkdir "$LAB/window"
cat > "$LAB/window/main.go" <<'GO'
package main

import (
	"fmt"
	"syscall"
	"unsafe"
)

// Prints the window Inno Setup's debugging server listens on: the newest of its
// two helper windows, and Windows lists the newest first.
func main() {
	user := syscall.NewLazyDLL("user32.dll")
	class := user.NewProc("GetClassNameW")
	var found []uintptr
	user.NewProc("EnumWindows").Call(syscall.NewCallback(func(w, _ uintptr) uintptr {
		b := make([]uint16, 200)
		class.Call(w, uintptr(unsafe.Pointer(&b[0])), 200)
		if syscall.UTF16ToString(b) == "TPUtilWindow" {
			found = append(found, w)
		}
		return 1
	}), 0)
	if len(found) == 2 {
		fmt.Printf("$%x", found[0])
	}
}
GO
# Go 1.20 is the last that runs on the Windows 7 this Wine imitates.
(cd "$LAB/app" && GOTOOLCHAIN=go1.20.14 GOOS=windows GOARCH=386 CGO_ENABLED=0 \
  go build -o "$LAB/src/installer/payload/wsl2distromanager.exe" main.go)
(cd "$LAB/window" && GOTOOLCHAIN=go1.20.14 GOOS=windows GOARCH=386 CGO_ENABLED=0 \
  go build -o "$LAB/window.exe" main.go)

cp LICENSE "$LAB/src/"
sed -e 's/"x64compatible"/"x86compatible"/' -e '/^ArchitecturesInstallIn64BitMode=/d' \
  installer/setup.iss > "$LAB/src/installer/setup.iss"
cat > "$LAB/src/installer/CodeDependencies.iss" <<'ISS'
[Code]
procedure Dependency_AddVC2015To2022;
begin
end;

<event('PrepareToInstall')>
function Test_PrepareToInstall(var NeedsRestart: Boolean): String;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to ParamCount do
    if ParamStr(I) = '/FAILTEST' then
      Result := 'failed on purpose';
end;
ISS

cat > "$LAB/case.sh" <<'SH'
label=$1; expected=$2; dir=$3; shift 3
c=~/.wine/drive_c
cp /lab/setup.exe $c/first.exe
timeout 40 wine 'C:\first.exe' /VERYSILENT /SUPPRESSMSGBOXES >/dev/null 2>&1
rm -f $c/launched.txt
mkdir -p $c/other; cp "$c/Program Files/WSL2 Distro Manager/wsl2distromanager.exe" $c/other/
mkdir -p "$c/$dir"; cp /lab/setup.exe "$c/$dir/setup.exe"
if [ "$1" = asked ]; then
  shift
  wine 'C:\first.exe' /DebugSpawnServer >/dev/null 2>&1 &
  window=
  for _ in $(seq 30); do
    window=$(wine /lab/window.exe 2>/dev/null) && [ -n "$window" ] && break
    sleep 1
  done
  [ -n "$window" ] || { echo "FAILED: $label: no window to start the app from"; exit 1; }
  set -- "/SPAWNWND=$window" "$@"
fi
timeout 50 wine "C:\\${dir//\//\\}\\setup.exe" "$@" >/dev/null 2>&1; code=$?
sleep 2
count=$(cat $c/launched.txt 2>/dev/null | wc -l)
[ "$count" = "$expected" ] && verdict=ok || verdict=FAILED
echo "$verdict: $label: started $count of $expected (setup exit $code)"
[ "$verdict" = ok ]
SH

docker network create "$NET" >/dev/null
docker run -d --rm --name "$NET" --network "$NET" alpine:3 \
  sh -c 'apk add -q xvfb && exec Xvfb :9 -screen 0 1024x768x24 -listen tcp -ac' >/dev/null
docker run --rm --platform linux/amd64 --entrypoint bash -v "$LAB:/lab" "$IMAGE" -c \
  'cp -r /lab/src /tmp/src && cd /tmp/src/installer && iscc setup.iss >/tmp/log 2>&1 || { cat /tmp/log; exit 1; }
   cp wsl2-distro-manager-setup.exe /lab/setup.exe'
until docker exec "$NET" pgrep Xvfb >/dev/null 2>&1; do sleep 1; done

pids=()
run() {
  docker run --rm --platform linux/amd64 --network "$NET" -e "DISPLAY=$NET:9" \
    --entrypoint bash -v "$LAB:/lab" "$IMAGE" /lab/case.sh "$@" &
  pids+=($!)
}
status=0
finish() { for pid in "${pids[@]}"; do wait "$pid" || status=1; done; pids=(); }

# What every released updater passes, and where it runs the setup from.
elevated=(/SILENT /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS /NORESTART)
app=(asked "${elevated[@]}")
folder=Temp/wsl-manager-update/2.9.0
run 'app update' 1 "$folder" "${app[@]}"
run 'app update, awkward folder' 1 "Temp/Jörg O'Neil \$(x);/WSL-Manager-Update/2.9.0" "${app[@]}"
run 'app update that fails' 1 "$folder" "${app[@]}" /SUPPRESSMSGBOXES /FAILTEST
run 'same flags, started by hand' 0 Downloads "${app[@]}"
finish
run 'already administrator' 0 "$folder" "${elevated[@]}"
run 'already administrator, fails' 0 "$folder" "${elevated[@]}" /SUPPRESSMSGBOXES /FAILTEST
run 'already administrator, says otherwise' 0 "$folder" '/SPAWNSM=1' "${elevated[@]}"
run 'other folder' 0 "$folder" "${app[@]}" '/DIR=C:\other'
run 'other folder, fails' 0 "$folder" "${app[@]}" /SUPPRESSMSGBOXES /FAILTEST '/DIR=C:\other'
finish
run 'WinGet' 0 Temp/WinGet /SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
run 'WinGet with progress' 0 Temp/WinGet /SP- /SILENT /SUPPRESSMSGBOXES /NORESTART
run 'WinGet that fails' 0 Temp/WinGet /SP- /VERYSILENT /SUPPRESSMSGBOXES /FAILTEST
finish
exit $status
