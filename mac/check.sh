#!/bin/sh
# Installs harnsy's macOS package on a clean Mac, step by step: a release
# whose harnsy does not start is no success; a fresh install; the next version
# over it, data kept; the same again; a harnsy whose service is gone is
# repaired; an update that fails goes back to the version before; a harnsy
# started by hand is refused.
# For the current user, as «Install for me only» does. The public log says PASS
# or FAIL for each step, all the rest goes to <report>/log.txt.
#
#   sh mac/check.sh <packages> <report>
set -u
dir=$(cd "${1:?the folder of the packages}" && pwd) || exit 1
mkdir -p "${2:?the folder of the report}" && report=$(cd "$2" && pwd) || exit 1
exec 3>&1 >"$report/log.txt" 2>&1
pkg() { echo "$dir/$1.pkg"; }
log="$HOME/Library/Logs/harnsy-installer.log"
label() { basename "$(ls "$HOME"/Library/LaunchAgents/*harnsy*.plist | head -1)" .plist; }
fail() {
    echo "FAIL: $*"
    echo "FAIL  $title" >&3
    echo "== installer log"; cat "$log" 2>/dev/null
    echo "== harnsy log"; tail -50 "$HOME/Library/Logs/harnsy/serve.log" 2>/dev/null
    exit 1
}
version() { curl -fsS --max-time 3 http://127.0.0.1:7788/api/cluster 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin).get("version",""))' 2>/dev/null; }
wait_version() {
    i=0
    while [ $i -lt 60 ]; do
        [ "$(version)" = "$1" ] && return 0
        sleep 2
        i=$((i + 1))
    done
    return 1
}
step() { passed; title=$*; echo; echo "== $*"; }
# windows_of <pid>: the windows of a program that are on the screen, by size.
cat >"${TMPDIR:-/tmp}/windows-of.swift" <<'SWIFT'
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for w in all where w[kCGWindowOwnerPID as String] as? Int == pid {
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    let width = b["Width"] as? Int ?? 0, height = b["Height"] as? Int ?? 0
    if width > 100 && height > 50 { print("window \(width)x\(height)") }
}
SWIFT
swiftc -o "${TMPDIR:-/tmp}/windows-of" "${TMPDIR:-/tmp}/windows-of.swift" || fail "the check could not build its own tool"
windows_of() { "${TMPDIR:-/tmp}/windows-of" "$1"; }
# shown <pid>: waits up to 30 s for a window of the program.
shown() {
    s=0
    while [ $s -lt 15 ]; do
        w=$(windows_of "$1")
        [ -z "$w" ] || { echo "seen after about $((s * 2)) s: $w"; return 0; }
        sleep 2
        s=$((s + 1))
    done
    return 1
}
passed() { [ -z "${title:-}" ] || echo "PASS  $title" >&3; }

echo "$(sw_vers -productVersion) $(uname -m)"

step "a first install whose harnsy does not start is no success, and is removed"
if installer -pkg "$(pkg 0)" -target CurrentUserHomeDirectory; then fail "it said done"; fi
[ -z "$(version)" ] || fail "harnsy answers: '$(version)'"
tail -3 "$log"
"$HOME/.local/bin/harnsy" uninstall </dev/null >/dev/null || fail "uninstall failed"
rm -rf "$HOME/.harnsy"
[ ! -e "$HOME/.local/bin/harnsy" ] || fail "uninstall left the program"

step "a fresh install"
installer -pkg "$(pkg 1)" -target CurrentUserHomeDirectory || fail "the installer refused or the postinstall failed"
[ -x "$HOME/.local/bin/harnsy" ] || fail "no ~/.local/bin/harnsy"
wait_version v99.0.1-check || fail "harnsy does not answer with v99.0.1-check (got '$(version)')"
code=$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:7788/)
[ "$code" = 200 ] || fail "the dashboard answers $code"
label=$(label)
launchctl print "gui/$(id -u)/$label" | sed -n '1,12p'
echo "kept across the update" > "$HOME/.harnsy/a-file-of-mine"
echo "installed, running, the dashboard answers 200"

step "this Mac got the build of its own chip"
if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ]; then chip=arm64; else chip=x86_64; fi
got=$(lipo -archs "$HOME/.local/bin/harnsy")
[ "$got" = $chip ] || fail "this Mac is $chip, the installed harnsy is $got"
echo "this Mac's own build: $got"

step "the next version over it, data kept"
installer -pkg "$(pkg 2)" -target CurrentUserHomeDirectory || fail "the update failed"
wait_version v99.0.2-check || fail "harnsy does not answer with v99.0.2-check (got '$(version)')"
grep -q "Signature OK" "$log" || fail "the signature was not checked first"
[ -f "$HOME/.harnsy/a-file-of-mine" ] || fail "the data directory lost its file"
[ -f "$HOME/.harnsy/update/prev/harnsy" ] || fail "the old build is not kept for a rollback"
echo "updated in place, data kept, the old build kept"

step "the same version again"
installer -pkg "$(pkg 2)" -target CurrentUserHomeDirectory || fail "the same version failed"
[ "$(version)" = v99.0.2-check ] || fail "harnsy moved: '$(version)'"
echo "nothing to do"

step "the same version repairs a harnsy whose service is gone"
launchctl bootout "gui/$(id -u)/$label"
rm -f "$HOME/Library/LaunchAgents/$label.plist"
sleep 3
[ -z "$(version)" ] || fail "the check could not stop harnsy"
installer -pkg "$(pkg 2)" -target CurrentUserHomeDirectory || fail "the repair failed"
wait_version v99.0.2-check || fail "not repaired: harnsy answers '$(version)'"
echo "repaired"

step "an update that fails goes back to the version before"
tmp=$(mktemp -d)
pkgutil --expand-full "$(pkg 3)" "$tmp/x" || fail "pkgutil could not expand the package"
mkdir "$tmp/bin"
cat > "$tmp/bin/launchctl" <<'SH'
#!/bin/sh
[ "$1" = kickstart ] && { echo "launchctl: kickstart refused (the check's failure)" >&2; exit 1; }
exec /bin/launchctl "$@"
SH
chmod +x "$tmp/bin/launchctl"
if PATH="$tmp/bin:$PATH" sh "$tmp/x/harnsy.pkg/Scripts/postinstall"; then fail "the update with harnsy not restarted did not fail"; fi
wait_version v99.0.2-check || fail "not rolled back: harnsy answers '$(version)'"
v=$("$HOME/.local/bin/harnsy" version 2>/dev/null | head -1)
case "$v" in *v99.0.2-check*) ;; *) fail "the installed binary says '$v', not v99.0.2-check" ;; esac
echo "rolled back to v99.0.2-check"

step "a harnsy started by hand is refused"
# With no service: from its own place, then from another folder with none
# installed. Refused soon, no file replaced, the running one left alone.
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/$label.plist"
sleep 3
[ -z "$(version)" ] || fail "the check could not stop harnsy"
# First a message of the check's own: is one seen here at all?
osascript -e 'display alert "check"' >/dev/null 2>&1 &
own=$!
screen=yes
shown "$own" || { screen=no; echo "this machine shows no message, not even the check's own: whether one is seen is not judged here"; }
kill "$own"; wait "$own" 2>/dev/null
place="$HOME/.local/bin/harnsy"
hand="$tmp/harnsy"
cp "$place" "$hand"
for run in "$place" "$hand"; do
    [ "$run" = "$place" ] || rm -f "$place"
    was=$(shasum "$place" 2>/dev/null)
    "$run" serve >"$report/by-hand.log" 2>&1 &
    pid=$!
    wait_version v99.0.2-check || fail "the harnsy started by hand does not answer"
    began=$(date +%s)
    if installer -pkg "$(pkg 3)" -target CurrentUserHomeDirectory; then fail "it said done"; fi
    echo "refused after $(($(date +%s) - began)) s"
    [ $(($(date +%s) - began)) -lt 60 ] || fail "it did not refuse at once"
    tail -3 "$log" | grep -q "started by hand" || fail "refused for another reason"
    [ "$was" = "$(shasum "$place" 2>/dev/null)" ] || fail "the program file was replaced"
    kill -0 "$pid" 2>/dev/null || fail "the harnsy started by hand was stopped"
    message=$(pgrep -n osascript) || fail "no message for the person"
    seen=yes
    [ $screen = no ] || shown "$message" || seen=no
    sleep 1
    screencapture -x "$report/by-hand-$(basename "$(dirname "$run")").png" || echo "no picture"
    if [ $seen = no ]; then
        ps -o pid,ppid,uid,stat,command -p "$message"
        sudo -n launchctl procinfo "$message" 2>&1 | grep -iE 'session|asid|domain|manager|uid' | head -20
        fail "the message for the person is not on the screen"
    fi
    pkill osascript
    kill "$pid"; wait "$pid" 2>/dev/null
done
# Stopped, it installs; the pages' pictures want the second version here.
installer -pkg "$(pkg 2)" -target CurrentUserHomeDirectory || fail "stopped, the installer still refuses"
wait_version v99.0.2-check || fail "not installed after it: harnsy answers '$(version)'"

passed
echo "== installer log"; cat "$log"
